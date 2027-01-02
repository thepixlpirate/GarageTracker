import CloudKit
import Foundation
import CoreLocation
import Observation
import SwiftData
import UIKit
import UserNotifications

/// Everything the screens share. The garage on this phone always works on its
/// own; a family server is optional and adds family tracking on top.
/// (iCloud family sharing comes later, with the developer account.)
@MainActor
@Observable
final class AppModel {
    enum Phase { case starting, welcome, ready }

    /// What a sign-in QR code holds: garagetracker://pair?server=...&code=...
    struct PairLink: Equatable {
        let server: URL
        let code: String
        /// Join as a copy (iCloud runs the family), from a server invite sent
        /// to someone already in an iCloud group.
        var copy = false
    }

    var phase: Phase = .starting
    private(set) var isDemo = false
    private(set) var serverURL: URL?
    private(set) var client: APIClient?

    private(set) var live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: []) {
        didSet { ChargeWatch.note(live.people) }
    }
    private(set) var vehicles: [GarageVehicle] = []
    private(set) var profile: Profile?
    /// "Connected to garage.example.com", shown briefly after connecting.
    var connectedMessage: String?
    /// Saved places (Home, Work...) from the family server.
    private(set) var places: [Place] = []
    private(set) var lastRefresh: Date?
    private(set) var refreshError: String?
    private(set) var trackerVin: String?

    /// Your own map icon (on this phone; also on the family server when connected).
    private(set) var myMapIcon: UIImage? = MyMapIcon.load()
    /// Your profile photo, kept on this phone too.
    private(set) var myPhoto: UIImage? = MyPhoto.load()

    /// A QR code or link that arrived while the app was open or launching.
    var pendingPair: PairLink?

    let tracking = TrackingService()
    let drive = DriveService()
    let safety = SafetyCenter()
    /// Family sharing through iCloud, used whenever there's no server.
    @ObservationIgnored let cloud = CloudFamily()

    /// The garage on this phone, and a throwaway one for Demo mode.
    @ObservationIgnored let localStore = LocalStore.main()
    @ObservationIgnored private(set) var demoStore = LocalStore.memory()

    var store: ModelContainer { isDemo ? demoStore : localStore }

    /// Signed in to your own server (optional)?
    var isConnected: Bool { client != nil }
    /// Family features work: through iCloud, your own server, or the demo.
    var hasFamily: Bool { true }
    /// The server keeps a copy, and iCloud runs the family (map, places,
    /// alerts). Phones that signed in before this existed keep the server
    /// running the family until switched in Settings.
    private(set) var serverCopy = false
    /// The server, when it runs the family; nil when iCloud does.
    var familyClient: APIClient? { serverCopy && cloudUsable ? nil : client }
    /// iCloud can run the family on this phone. When it can't (no iCloud
    /// sign-in, or a copy of the app without iCloud), a connected server runs
    /// it instead, so the map stays live.
    var cloudUsable: Bool { CloudFamily.isEntitled && !cloud.signedOut }
    /// The family runs through iCloud (with or without a server keeping a copy)?
    var usesCloud: Bool { !isDemo && familyClient == nil }

    @ObservationIgnored private let images = NSCache<NSString, UIImage>()
    private var defaults: UserDefaults { .standard }

    private enum Key {
        static let server = "server.url"
        static let serverCopy = "server.copy"
        static let demo = "demo.on"
        static let deviceId = "app.deviceId"
        static let trackerId = "tracker.deviceId"
        static let trackerVin = "tracker.vin"
        static let deviceKey = "app.deviceKey"
        static let trackerIdentifier = "tracker.identifier"
        static let onboarded = "app.onboarded"
    }

    // MARK: - Starting up

    func start() {
        guard phase == .starting else { return }
        // For automated screenshots: "-demo" opens the demo, "-welcome" the first screen.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-welcome") {
            for key in [Key.server, Key.demo, Key.onboarded] { defaults.removeObject(forKey: key) }
            phase = .welcome
            return
        }
        TireChecks.schedule()
        TripHistory.prune(localStore.mainContext)
        // Registration, insurance and the like: make sure every renewal heads-up is set.
        for document in (try? localStore.mainContext.fetch(FetchDescriptor<CarDocument>())) ?? [] {
            Notifier.schedule(document)
        }
        restoreOffline()
        tracking.extraItems = { [weak self] in self?.drive.telemetryItems() ?? [] }
        safety.app = self
        drive.onPossibleCrash = { [weak self] spot in self?.safety.possibleCrash(at: spot) }
        tracking.onLocation = { [weak self] location in
            guard let self else { return }
            if !self.isDemo { PhoneMiles.note(location, drive: self.drive, context: self.localStore.mainContext) }
            guard self.usesCloud else { return }
            Task { await self.cloud.publish(location, sharing: self.profile?.shareLocation ?? true) }
        }
        drive.onTripSaved = { [weak self] trip in
            guard let self else { return }
            self.lastTripEnd = Date()
            Task { await self.upload(trip) }
            // Worked out now, but never shown until parked a few minutes.
            self.updateBadges()
        }
        if arguments.contains("-demo") || defaults.bool(forKey: Key.demo) {
            enterDemo()
            return
        }
        if let text = defaults.string(forKey: Key.server), let url = URL(string: text),
           let key = Keychain.get(Key.deviceKey) {
            serverURL = url
            client = APIClient(server: url, deviceKey: key)
            serverCopy = defaults.bool(forKey: Key.serverCopy)
            trackerVin = defaults.string(forKey: Key.trackerVin)
            defaults.set(true, forKey: Key.onboarded)
        }
        configureTracking()
        drive.attach(localStore.mainContext, demo: false)
        phase = defaults.bool(forKey: Key.onboarded) ? .ready : .welcome
        // Anything saved in the garage goes to the server and iCloud right away.
        let garage = localStore.mainContext
        NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] note in
            guard (note.object as? ModelContext) === garage else { return }
            MainActor.assumeIsolated { self?.garageSaved() }
        }
        Task { await refresh() }
    }

    // MARK: - Garage sync

    /// When the garage last finished syncing (Settings > Sync now).
    var lastGarageSync: Date?
    var syncingGarage = false
    @ObservationIgnored private var syncSoon: Task<Void, Never>?
    @ObservationIgnored private var quietUntil = Date.distantPast

    /// Send this phone's garage changes and bring in the website's, now.
    func syncGarageNow() async {
        guard !isDemo, !syncingGarage, phase == .ready else { return }
        syncingGarage = true
        defer {
            syncingGarage = false
            // The sync's own saves don't start another one.
            quietUntil = Date().addingTimeInterval(3)
        }
        let context = localStore.mainContext
        if cloudReady { await CarShares.sync(cloud: cloud, context: context, force: true) }
        if let client, GarageChoice.decided(self) {
            await GarageSync.run(client: client, context: context, force: true)
            await ServerCopy.pullGarage(client: client, context: context, force: true, cloud: cloud)
            if serverCopy && cloudUsable { await CarShares.mirrorToServer(app: self, client: client, context: context) }
            if let garage: Dashboard = try? await client.get("/api/dashboard?mine=true") {
                if serverCopy && cloudUsable {
                    vehicles = garage.vehicles.filter { !$0.sharedWithMe }
                } else {
                    vehicles = garage.vehicles
                    await ServerShared.update(garage.vehicles, client: client, context: context)
                }
            }
        }
        lastGarageSync = Date()
    }

    /// Something in the garage was saved: send it within a couple of seconds.
    private func garageSaved() {
        guard !isDemo, !syncingGarage, Date() > quietUntil, phase == .ready else { return }
        syncSoon?.cancel()
        syncSoon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.syncGarageNow()
        }
    }

    /// "Get started": use the app on this phone, no server.
    func startOnPhone() {
        defaults.set(true, forKey: Key.onboarded)
        if isDemo { leaveDemo() }
        tracking.configureCloud(true)
        drive.attach(localStore.mainContext, demo: false)
        Notifier.askPermission()
        phase = .ready
    }

    private func configureTracking() {
        tracking.configureCloud(!isDemo)
        guard let serverURL, let identifier = Keychain.get(Key.trackerIdentifier) else {
            tracking.configure(ingestURL: nil, identifier: nil)
            return
        }
        tracking.configure(ingestURL: Self.ingestURL(for: serverURL), identifier: identifier)
    }

    nonisolated static func ingestURL(for server: URL) -> URL? {
        URL(string: server.absoluteString + "/api/v1/traccar")
    }

    // MARK: - Pairing links

    nonisolated static func parsePairLink(_ url: URL) -> PairLink? {
        guard url.scheme?.lowercased() == "garagetracker",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let query = parts.queryItems ?? []
        guard let serverText = query.first(where: { $0.name == "server" })?.value,
              let code = query.first(where: { $0.name == "code" })?.value, !code.isEmpty,
              let server = APIClient.normalize(serverText)
        else { return nil }
        let copy = query.first(where: { $0.name == "copy" })?.value == "1"
        return PairLink(server: server, code: code, copy: copy)
    }

    func open(_ url: URL) {
        if let link = Self.parsePairLink(url) {
            // An invite made in the demo opens the demo family.
            if link.server.host == "garage.example.com" {
                if !isDemo { startDemo() }
                selectedTab = .map
                return
            }
            pendingPair = link
            return
        }
        guard url.scheme == "garagetracker" else { return }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func query(_ name: String) -> String? { parts?.queryItems?.first { $0.name == name }?.value }
        let id = url.pathComponents.dropFirst().first
        switch url.host {
        case "person":
            selectedTab = .map
            if let id, let value = Int(id) { route = .person(value) }
        case "car":
            selectedTab = .garage
            if let id, let uuid = UUID(uuidString: id) { route = .car(uuid) }
        case "log":
            selectedTab = .garage
            route = .log(query("car").flatMap(UUID.init(uuidString:)), query("code"))
        case "fuel":
            selectedTab = .garage
            route = .fuel(query("car").flatMap(UUID.init(uuidString:)), scan: query("scan") == "1")
        case "document":
            selectedTab = .garage
            route = .document(query("car").flatMap(UUID.init(uuidString:)))
        case "addvehicle":
            selectedTab = .garage
            route = .addVehicle
        case "garage":
            selectedTab = .garage
        case "map":
            selectedTab = .map
        default:
            break
        }
    }

    /// Where a widget (or link) asked to go. The screen that shows it clears it.
    enum Route: Equatable {
        case person(Int)
        case car(UUID)
        case log(UUID?, String?)
        case fuel(UUID?, scan: Bool = false)
        case document(UUID?)
        case addVehicle
    }

    var route: Route?

    // MARK: - Signing in

    var deviceName: String { UIDevice.current.name }

    /// Check a typed address is a GarageTracker server that's ready for the app.
    func check(serverText: String) async throws -> URL {
        guard let url = APIClient.normalize(serverText) else {
            throw APIError(status: 0, message: "Type your server's address, like garage.example.com")
        }
        // Plain http:// only works on your home network; anywhere else it
        // has to be a secure https:// address.
        if url.scheme?.lowercased() == "http", !APIClient.isLocal(url) {
            throw APIError(status: 0, message: "The address needs to be secure: https:// instead of http://. Set up a secure address for your server (a Cloudflare tunnel or Tailscale gives you one), then try again.")
        }
        let info = try await APIClient.info(server: url)
        if info.apiVersion > 1 {
            throw APIError(status: 0, message: "Your server is newer than this app. Update GarageTracker from the App Store.")
        }
        if !info.signInReady {
            throw APIError(
                status: 0,
                message: "Sign-in is turned off on that server. On its website, open Settings and turn Sign-in on under Server. Then try again."
            )
        }
        return url
    }

    /// Typing in a server: it keeps a copy, and iCloud runs the family.
    func signIn(server: URL, username: String, password: String, copy: Bool = true) async throws {
        let client = APIClient(server: server, deviceKey: nil)
        let signed = try await client.login(username: username, password: password, deviceName: deviceName)
        await finishSignIn(server: server, client: client, signed: signed, copy: copy)
    }

    /// A link or QR code. It keeps a copy when it says so ("copy=1", sent to
    /// people already in an iCloud group) or when this phone is already in an
    /// iCloud group; otherwise (a family run on the server) the server runs it.
    func pair(_ link: PairLink) async throws {
        _ = try await check(serverText: link.server.absoluteString)
        let inCloudGroup = !isDemo && !cloud.circles().isEmpty
        let client = APIClient(server: link.server, deviceKey: nil)
        let signed = try await client.pair(code: link.code, deviceName: deviceName)
        await finishSignIn(server: link.server, client: client, signed: signed, copy: link.copy || inCloudGroup)
    }

    /// Join a family that runs its own server, with the 8-character code
    /// from their invite. This phone's garage stays; it just starts sharing
    /// with that server's family instead of the one it shared with before.
    func joinServer(code text: String, server serverText: String) async throws {
        let code = text.uppercased().filter { $0.isLetter || $0.isNumber }
        guard code.count == 8 else { throw CloudError("Invite codes are 8 letters and numbers, like ABCD-2345.") }
        let server = try await check(serverText: serverText)
        let newClient = APIClient(server: server, deviceKey: nil)
        // Sign in first, so a wrong code leaves everything as it was.
        let signed = try await newClient.pair(code: code, deviceName: deviceName)
        if let old = client {
            // Tidy up this phone on the server it used before (best effort).
            if let tracker = defaults.string(forKey: Key.trackerId) {
                try? await old.sendNoContent("DELETE", "/api/profile/me/trackers/\(tracker)")
            }
            let deviceId = defaults.integer(forKey: Key.deviceId)
            if deviceId > 0 { try? await old.sendNoContent("DELETE", "/api/app/devices/\(deviceId)") }
        }
        tracking.reset()
        Keychain.set(nil, for: Key.trackerIdentifier)
        defaults.removeObject(forKey: Key.trackerId)
        defaults.removeObject(forKey: Key.trackerVin)
        trackerVin = nil
        places = []
        let inCloudGroup = !isDemo && cloudReady && !cloud.circles().isEmpty
        await finishSignIn(server: server, client: newClient, signed: signed, copy: inCloudGroup)
    }

    private func finishSignIn(server: URL, client: APIClient, signed: SignedIn, copy: Bool) async {
        Keychain.set(signed.deviceKey, for: Key.deviceKey)
        defaults.set(copy, forKey: Key.serverCopy)
        serverCopy = copy
        defaults.set(server.absoluteString, forKey: Key.server)
        defaults.set(signed.deviceId, forKey: Key.deviceId)
        defaults.set(false, forKey: Key.demo)
        defaults.set(true, forKey: Key.onboarded)
        if isDemo { leaveDemo() }
        drive.attach(localStore.mainContext, demo: false)
        isDemo = false
        serverURL = server
        self.client = client

        await ensureTracker(client)
        // Signing in to a family means sharing with it: on from the start, so
        // nobody is left wondering why the family can't see them.
        tracking.setEnabled(true)
        phase = .ready
        await refresh()
        let host = server.host() ?? server.absoluteString
        if let name = profile?.name, !name.isEmpty {
            connectedMessage = "Connected to \(host) as \(name)"
        } else {
            connectedMessage = "Connected to \(host)"
        }
    }

    /// This phone's own tracker, so it can share your location. Made at sign-in,
    /// or once a phone that was waiting for approval gets let in.
    private func ensureTracker(_ client: APIClient) async {
        if Keychain.get(Key.trackerIdentifier) == nil {
            let made: TrackerCreated? = try? await client.send(
                "POST", "/api/profile/me/trackers", body: ["label": "GarageTracker app (\(deviceName))"]
            )
            if let made {
                Keychain.set(made.identifier, for: Key.trackerIdentifier)
                defaults.set(made.deviceId, forKey: Key.trackerId)
            }
        }
        configureTracking()
    }

    // MARK: - Badges

    /// Your own badges (only you see them).
    var badges: [BadgeProgress] = []
    /// A badge just earned, shown once you're parked.
    var newBadge: BadgeProgress?
    @ObservationIgnored var lastTripEnd: Date?
    /// Places have come in at least once since the app opened, so an empty
    /// list really means none (not "not loaded yet").
    @ObservationIgnored var placesLoaded = false

    func updateBadges() {
        Badges.demo = isDemo
        badges = Badges.update(
            context: localStore.mainContext,
            contacts: safety.contacts.count,
            places: places.map(\.name),
            settled: placesLoaded || isDemo || client == nil && !cloudReady
        )
        showNextBadge()
    }

    /// Show the next new badge, but only when it's safe (not driving).
    func showNextBadge() {
        guard newBadge == nil, Badges.canShowNow(drive: drive, lastTripEnd: lastTripEnd),
              let id = Badges.unseen.first, let progress = badges.first(where: { $0.id == id }) else { return }
        newBadge = progress
    }

    func dismissNewBadge() {
        if let newBadge { Badges.markSeen(newBadge.id) }
        newBadge = nil
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.6))
            showNextBadge()
        }
    }

    // MARK: - Approving new phones (your own server)

    /// This phone signed in with a password and waits for one of your other
    /// phones (or a group admin) to let it in.
    var waitingForApproval = false
    /// New phones asking to sign in: as you, or as anyone if you're an admin.
    var phonesWaiting: [WaitingPhone] = []

    func approvePhone(_ phone: WaitingPhone) async {
        guard let client else { return }
        try? await client.sendNoContent("POST", "/api/app/devices/\(phone.id)/approve")
        phonesWaiting.removeAll { $0.id == phone.id }
    }

    func denyPhone(_ phone: WaitingPhone) async {
        guard let client else { return }
        try? await client.sendNoContent("DELETE", "/api/app/devices/\(phone.id)")
        phonesWaiting.removeAll { $0.id == phone.id }
    }

    func startDemo() {
        defaults.set(true, forKey: Key.demo)
        enterDemo()
    }

    private func enterDemo() {
        isDemo = true
        serverURL = nil
        client = nil
        tracking.configure(ingestURL: nil, identifier: nil)
        // Left last time: start the demo garage fresh. (Erasing it while it
        // was still on screen crashed, so it's done here instead.)
        if defaults.bool(forKey: "demo.reset") {
            demoStore = LocalStore.memory()
            LocalStore.eraseDemo()
            defaults.set(false, forKey: "demo.reset")
        }
        demoStore = LocalStore.demo()
        // Fill it with the made-up family's garage the first time only.
        let existing = (try? demoStore.mainContext.fetchCount(FetchDescriptor<Car>())) ?? 0
        if existing == 0 { DemoData.seed(demoStore.mainContext) }
        drive.attach(demoStore.mainContext, demo: true)
        profile = DemoData.profile
        vehicles = DemoData.vehicles
        live = demoLive()
        lastRefresh = Date()
        refreshError = nil
        phase = .ready
    }

    /// Leave the demo and go back to the first screen.
    func leaveDemo() {
        Task { await LiveDrives.endAll() }
        // The demo garage is wiped the next time the demo starts.
        defaults.set(true, forKey: "demo.reset")
        defaults.set(false, forKey: Key.demo)
        isDemo = false
        drive.attach(localStore.mainContext, demo: false)
        profile = nil
        vehicles = []
        // The demo's places (Home, School…) must not count toward real badges.
        places = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
    }

    /// Disconnect from the family server. The garage on this phone stays.
    func signOut() async {
        if let client {
            if let tracker = defaults.string(forKey: Key.trackerId) {
                try? await client.sendNoContent("PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": nil])
                try? await client.sendNoContent("DELETE", "/api/profile/me/trackers/\(tracker)")
            }
            let deviceId = defaults.integer(forKey: Key.deviceId)
            if deviceId > 0 { try? await client.sendNoContent("DELETE", "/api/app/devices/\(deviceId)") }
        }
        tracking.reset()
        Keychain.set(nil, for: Key.deviceKey)
        Keychain.set(nil, for: Key.trackerIdentifier)
        for key in [Key.server, Key.serverCopy, Key.demo, Key.deviceId, Key.trackerId, Key.trackerVin] {
            defaults.removeObject(forKey: key)
        }
        let wasDemo = isDemo
        if wasDemo { leaveDemo() }
        client = nil
        serverCopy = false
        serverURL = nil
        profile = nil
        vehicles = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
        trackerVin = nil
        places = []
        images.removeAllObjects()
        // Signed out: this phone stops sharing and goes back to the start.
        // The garage on this phone stays.
        tracking.configureCloud(false)
        defaults.set(false, forKey: Key.onboarded)
        phase = .welcome
    }

    /// Disconnect from your own server and go back to iCloud family sharing,
    /// without signing out of the app. The server keeps its own copy.
    func forgetServer() async {
        guard let client else { return }
        if let tracker = defaults.string(forKey: Key.trackerId) {
            try? await client.sendNoContent("PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": nil])
            try? await client.sendNoContent("DELETE", "/api/profile/me/trackers/\(tracker)")
        }
        let deviceId = defaults.integer(forKey: Key.deviceId)
        if deviceId > 0 { try? await client.sendNoContent("DELETE", "/api/app/devices/\(deviceId)") }
        Keychain.set(nil, for: Key.deviceKey)
        Keychain.set(nil, for: Key.trackerIdentifier)
        for key in [Key.server, Key.serverCopy, Key.deviceId, Key.trackerId, Key.trackerVin] {
            defaults.removeObject(forKey: key)
        }
        self.client = nil
        serverCopy = false
        serverURL = nil
        vehicles = []
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
        trackerVin = nil
        places = []
        images.removeAllObjects()
        configureTracking()
        tracking.configureCloud(true)
        phase = .ready
        await refresh()
    }

    /// Delete everything GarageTracker keeps: your groups and location in
    /// iCloud, and on this phone the garage, trips, emergency contacts,
    /// settings and the map icon. Also disconnects from a family server.
    /// (Apple requires apps to offer this.)
    func eraseEverything() async {
        if (!isConnected || serverCopy) && !isDemo { await cloud.eraseMine() }
        if isConnected || isDemo { await signOut() }
        MyMapIcon.remove()
        myMapIcon = nil
        safety.eraseAll()
        let context = localStore.mainContext
        try? context.delete(model: Trip.self)
        try? context.delete(model: FuelEntry.self)
        try? context.delete(model: ServiceEntry.self)
        try? context.delete(model: ReminderItem.self)
        try? context.delete(model: CarDocument.self)
        try? context.delete(model: Shop.self)
        try? context.delete(model: Car.self)
        try? context.save()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        drive.speedingKmh = 128.75
        if let domain = Bundle.main.bundleIdentifier {
            defaults.removePersistentDomain(forName: domain)
        }
        isDemo = false
        drive.attach(localStore.mainContext, demo: false)
        phase = .welcome
    }

    // MARK: - Data

    func refresh() async {
        defer { updateBadges() }
        await safety.refresh()
        if isDemo {
            live = demoLive()
            if places.isEmpty { places = demoPlaces }
            lastRefresh = Date()
            return
        }
        guard let client else {
            await refreshCloud()
            return
        }
        if serverCopy && cloudUsable {
            // iCloud runs the family; the server just gets this phone's copy.
            await refreshCloud()
            await refreshServerCopy(client)
            return
        }
        do {
            async let liveCall: LiveResponse = client.get("/api/tracking/live")
            async let garageCall: Dashboard = client.get("/api/dashboard?mine=true")
            async let profileCall: Profile = client.get("/api/profile/me")
            let (newLive, garage, me) = try await (liveCall, garageCall, profileCall)
            live = newLive
            vehicles = garage.vehicles
            profile = me
            // The family can see "Sharing location" for you, so the phone has to
            // be sending. (Joining used to leave it switched off on the phone.)
            if me.shareLocation && !tracking.isEnabled { tracking.setEnabled(true) }
            await ServerShared.update(garage.vehicles, client: client, context: localStore.mainContext)
            if waitingForApproval {
                // Just let in: start sharing this phone's location.
                waitingForApproval = false
                await ensureTracker(client)
            }
            // Places saved on this phone before the server was there move up now.
            for local in PhonePlaces.all {
                let up: [String: Any?] = ["name": local.name, "latitude": local.latitude, "longitude": local.longitude,
                                          "radius_m": local.radiusM, "notify": local.notify]
                if (try? await client.send("POST", "/api/places", body: up) as Place) != nil { PhonePlaces.remove(local) }
            }
            if let saved: [Place] = try? await client.get("/api/places") {
                places = saved
                placesLoaded = true
            }
            // Older servers don't have this; it just stays empty.
            phonesWaiting = ((try? await client.get("/api/app/devices/waiting")) as [WaitingPhone]?)?
                .filter { $0.id != defaults.integer(forKey: Key.deviceId) } ?? []
            lastRefresh = Date()
            refreshError = nil
            offlineSince = nil
            saveOffline()
            tracking.flush()
            await uploadPendingTrips()
            await GarageChoice.check(app: self, client: client)
            if GarageChoice.decided(self) {
                await GarageSync.run(client: client, context: localStore.mainContext)
                await ServerCopy.pullGarage(client: client, context: localStore.mainContext, cloud: cloud)
                lastGarageSync = Date()
            }
        } catch let error as APIError where error.status == 403 && error.message.localizedCaseInsensitiveContains("approval") {
            waitingForApproval = true
            refreshError = nil
        } catch let error as APIError where error.status == 401 {
            refreshError = "This phone was signed out of your server. Sign in again in Settings."
        } catch {
            refreshError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if live.people.isEmpty { restoreOffline() }
            offlineSince = offlineSince ?? lastRefresh ?? savedOfflineDate
        }
    }

    // MARK: - Server copy

    /// Something wrong with the server copy (the app keeps working through iCloud).
    var serverCopyProblem: String?
    /// Phone garage or server garage? Asked once per server.
    var garageQuestion: GarageQuestion?

    /// Send this phone's copy to the server, and pick up what changed there.
    /// Never touches the map: that comes from iCloud.
    private func refreshServerCopy(_ client: APIClient) async {
        do {
            let garage: Dashboard = try await client.get("/api/dashboard?mine=true")
            // Vehicles shared with you come through iCloud here, not the server.
            vehicles = garage.vehicles.filter { !$0.sharedWithMe }
            if waitingForApproval {
                waitingForApproval = false
                await ensureTracker(client)
            }
            phonesWaiting = ((try? await client.get("/api/app/devices/waiting")) as [WaitingPhone]?)?
                .filter { $0.id != defaults.integer(forKey: Key.deviceId) } ?? []
            serverCopyProblem = nil
            tracking.flush()
            await uploadPendingTrips()
            await GarageChoice.check(app: self, client: client)
            if GarageChoice.decided(self) {
                await GarageSync.run(client: client, context: localStore.mainContext)
                await ServerCopy.pullGarage(client: client, context: localStore.mainContext, cloud: cloud)
                lastGarageSync = Date()
                await CarShares.mirrorToServer(app: self, client: client, context: localStore.mainContext)
            }
            await ServerCopy.syncPlaces(app: self, client: client)
            // Fresh invites for anyone in the group who hasn't answered yet.
            if invitedGroupToServer { _ = try? await inviteGroupToServer() }
        } catch let error as APIError where error.status == 403 && error.message.localizedCaseInsensitiveContains("approval") {
            waitingForApproval = true
        } catch let error as APIError where error.status == 401 {
            serverCopyProblem = "This phone was signed out of your server. Sign in again in Settings."
        } catch {
            serverCopyProblem = "Your server can't be reached right now. Everything keeps working through iCloud, and the copy catches up later."
        }
    }

    // MARK: - Inviting the iCloud group to the server

    private static let invitedKey = "serverCopy.invited"
    /// You've asked your iCloud group to also save a copy on your server.
    var invitedGroupToServer: Bool { defaults.bool(forKey: Self.invitedKey) }

    /// Leave each person in your iCloud group a one-tap invite to also save a
    /// copy on your server. Invites last two days; fresh ones are left again
    /// for anyone who hasn't answered (and anyone new in the group).
    @discardableResult
    func inviteGroupToServer() async throws -> Int {
        guard let client, let serverURL, serverCopy else {
            throw APIError(status: 0, message: "Connect your server first, in Settings.")
        }
        defaults.set(true, forKey: Self.invitedKey)
        var sent = 0
        for member in cloud.otherMembers() {
            let state = cloud.serverInviteState(for: member.user)
            if state?.done == true || state?.fresh == true { continue }
            var body: [String: Any?] = [:]
            if let id = state?.serverUserId { body["user_id"] = id } else { body["name"] = member.name }
            let invite: Invite = try await client.send("POST", "/api/app/invite", body: body)
            await cloud.postServerInvite(for: member.user, server: serverURL.absoluteString, code: invite.code,
                                         serverUserId: invite.userId, expires: Date().addingTimeInterval(TimeInterval(invite.expiresIn)))
            sent += 1
        }
        return sent
    }

    /// An invite someone in your iCloud group left you, to also save a copy on their server.
    var serverInvite: CloudFamily.ServerInviteNote? {
        guard !isDemo, client == nil else { return nil }
        _ = lastRefresh // Read again after each refresh.
        return cloud.serverInvites().first { note in
            note.expires > Date() && (defaults.object(forKey: "serverInvite.snooze.\(note.id)") as? Date ?? .distantPast) < Date()
        }
    }

    func acceptServerInvite(_ note: CloudFamily.ServerInviteNote) async throws {
        guard let server = APIClient.normalize(note.server) else {
            throw APIError(status: 0, message: "That invite's server address doesn't look right.")
        }
        try await pair(PairLink(server: server, code: note.code, copy: true))
        await cloud.markServerInviteDone()
        phase = .ready
        await refresh()
    }

    func snoozeServerInvite(_ note: CloudFamily.ServerInviteNote) {
        defaults.set(Date().addingTimeInterval(7 * 86_400), forKey: "serverInvite.snooze.\(note.id)")
        lastRefresh = Date()
    }

    /// The group's places again, after the server copy changed some.
    func reloadCloudPlaces() { places = cloud.places() + PhonePlaces.all }

    /// iCloud is signed in and can hold the group's places.
    var cloudReady: Bool { CloudFamily.isEntitled && cloud.available }

    /// Switch who runs the family: iCloud (the server keeps a copy) or the server.
    func setServerCopy(_ on: Bool) async {
        defaults.set(on, forKey: Key.serverCopy)
        serverCopy = on
        live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: [])
        places = []
        configureTracking()
        await refresh()
    }

    // MARK: - Offline

    /// Set while the map shows the last spots it saw, because it can't reach
    /// iCloud or your server right now.
    var offlineSince: Date?

    /// iCloud is out of room, so this phone's spot and alerts can't reach the group.
    var iCloudFull = false

    private struct OfflineSnapshot: Codable {
        let at: Date
        let people: [LivePerson]
        let places: [Place]
    }

    private var offlineFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("last-known.json")
    }

    private var savedOfflineDate: Date? {
        (try? offlineFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Keep the latest spots on this phone, for when there's no signal.
    private func saveOffline() {
        guard !isDemo, !live.people.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(OfflineSnapshot(at: Date(), people: live.people, places: places)) else { return }
        try? FileManager.default.createDirectory(at: offlineFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: offlineFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Show the last spots saved on this phone until fresh ones arrive.
    private func restoreOffline() {
        guard !isDemo, live.people.isEmpty, let data = try? Data(contentsOf: offlineFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let saved = try? decoder.decode(OfflineSnapshot.self, from: data) else { return }
        live = LiveResponse(positions: [], serverTime: saved.at, drivers: [:], people: saved.people)
        if places.isEmpty { places = saved.places }
    }

    /// Load the family from iCloud.
    private func refreshCloud() async {
        await cloud.refresh()
        // Vehicles shared with chosen people ("Who can see this").
        if cloudReady { await CarShares.sync(cloud: cloud, context: localStore.mainContext) }
        let me = cloud.myNumber ?? 0
        let sharing = defaults.object(forKey: "cloud.sharing") as? Bool ?? true
        profile = Profile(userId: me, name: cloud.myName, avatarUrl: nil, shareLocation: sharing,
                          markerStyle: defaults.string(forKey: MyLook.styleKey),
                          markerIcon: defaults.string(forKey: MyLook.iconKey),
                          markerColor: defaults.string(forKey: MyLook.colorKey),
                          isAdmin: true)
        var fresh = cloud.people()
        // You're always on your own map, even before you're in a group (or
        // when iCloud isn't reachable): from this phone's own location.
        if !fresh.contains(where: { $0.driver.userId == me }),
           let here = drive.lastFix ?? CLLocationManager().location {
            let battery = UIDevice.current.batteryLevel
            fresh.insert(LivePerson(
                driver: Driver(userId: me, name: cloud.myName, avatarUrl: nil,
                               markerColor: defaults.string(forKey: MyLook.colorKey), seenAt: here.timestamp,
                               markerStyle: defaults.string(forKey: MyLook.styleKey),
                               markerIcon: defaults.string(forKey: MyLook.iconKey)),
                latitude: here.coordinate.latitude, longitude: here.coordinate.longitude,
                timestamp: here.timestamp,
                speedKmh: here.speed >= 0 ? here.speed * 3.6 : nil,
                batteryPct: battery >= 0 ? Double(battery * 100) : nil,
                atPlace: cloud.places().first { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here) <= Double(max($0.radiusM, 75)) }?.name,
                inVin: nil,
                charging: [.charging, .full].contains(UIDevice.current.batteryState)
            ), at: 0)
        }
        if cloud.lastError != nil && fresh.count <= 1 && cloud.people().isEmpty && savedOfflineDate != nil {
            restoreOffline()
            offlineSince = offlineSince ?? savedOfflineDate
        } else {
            live = LiveResponse(positions: [], serverTime: Date(), drivers: [:], people: fresh)
            // Places saved on this phone before iCloud was there move up now.
            if cloudReady, !PhonePlaces.all.isEmpty {
                for local in PhonePlaces.all {
                    var up = local
                    up.id = 0
                    if (try? await cloud.savePlace(up)) != nil { PhonePlaces.remove(local) }
                }
            }
            places = cloud.places() + PhonePlaces.all
            if cloud.lastError == nil { placesLoaded = true }
            offlineSince = cloud.lastError == nil ? nil : offlineSince
            if cloud.lastError == nil { saveOffline() }
        }
        lastRefresh = Date()
        refreshError = cloud.lastError
        iCloudFull = cloud.storageFull
        if iCloudFull && !defaults.bool(forKey: "cloud.fullNotified") {
            defaults.set(true, forKey: "cloud.fullNotified")
            Notifier.now(id: "icloud-full", title: "Your iCloud storage is full",
                         body: "Your group can't see your latest location until you free up some space in iCloud.")
        } else if !iCloudFull {
            defaults.set(false, forKey: "cloud.fullNotified")
        }
    }

    /// Start a family (a first group) in iCloud.
    func startFamily(named name: String, yourName: String) async throws {
        let trimmed = yourName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { cloud.myName = trimmed }
        try await cloud.createGroup(named: name.isEmpty ? "Family" : name)
        tracking.setEnabled(true)
        await refresh()
    }

    /// Someone tapped an iCloud invite link to join a group.
    func acceptInvite(_ metadata: CKShare.Metadata) {
        Task {
            if isDemo { leaveDemo() }
            defaults.set(true, forKey: Key.onboarded)
            do {
                try await cloud.accept(metadata)
                tracking.setEnabled(true)
                connectedMessage = "You joined \(metadata.share[CKShare.SystemFieldKey.title] as? String ?? "the family")"
                phase = .ready
                await refresh()
            } catch {
                refreshError = CloudFamily.describe(error)
            }
        }
    }

    /// Change the name your family sees.
    func setName(_ name: String) async throws {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty else { return }
        if isDemo {
            profile?.name = clean
            live = demoLive()
            return
        }
        if usesCloud {
            cloud.myName = clean
            profile?.name = clean
            if let spot = CLLocationManager().location {
                await cloud.publish(spot, force: true, sharing: profile?.shareLocation ?? true)
            }
            if serverCopy, let client {
                let _: Profile? = try? await client.send("PUT", "/api/profile/me/name", body: ["display_name": clean])
            }
            return
        }
        guard let client else { return }
        profile = try await client.send("PUT", "/api/profile/me/name", body: ["display_name": clean])
    }

    func setSharing(_ on: Bool) async throws {
        if isDemo {
            profile?.shareLocation = on
            return
        }
        if usesCloud {
            defaults.set(on, forKey: "cloud.sharing")
            profile?.shareLocation = on
            if let spot = CLLocationManager().location { await cloud.publish(spot, force: true, sharing: on) }
            if serverCopy, let client {
                let _: Profile? = try? await client.send("PUT", "/api/profile/me/sharing", body: ["share_location": on])
            }
            return
        }
        guard let client else { return }
        profile = try await client.send("PUT", "/api/profile/me/sharing", body: ["share_location": on])
    }

    /// Let this phone also move a vehicle while you drive it (nil for none).
    func setTrackerVehicle(_ vin: String?) async throws {
        if isDemo {
            trackerVin = vin
            return
        }
        guard let client, let tracker = defaults.string(forKey: Key.trackerId) else {
            throw APIError(status: 0, message: "This phone isn't set up to share its location yet.")
        }
        let info: TrackerInfo = try await client.send(
            "PUT", "/api/profile/me/trackers/\(tracker)/vehicle", body: ["vin": vin]
        )
        trackerVin = info.vin
        defaults.set(info.vin, forKey: Key.trackerVin)
    }

    // MARK: - Driving reports

    /// Send a finished drive's safety numbers to the family server.
    func upload(_ trip: Trip) async {
        if usesCloud, !trip.uploaded, trip.end != nil {
            let first = cloud.myName.split(separator: " ").first.map(String.init) ?? "Someone"
            let distance = Units.miles ? String(format: "%.1f mi", trip.distanceKm / 1.609344) : String(format: "%.1f km", trip.distanceKm)
            await cloud.sendAlert(kind: "drive", title: "\(first) finished a drive", body: "\(distance) · score \(trip.score)", category: "drives")
            trip.uploaded = true
            if !serverCopy { return }
        }
        // To the server: the family's server, or its copy.
        guard let client, !isDemo, let end = trip.end else { return }
        if serverCopy ? ServerCopy.sentTrips.contains(trip.id.uuidString) : trip.uploaded { return }
        let iso = ISO8601DateFormatter()
        let body: [String: Any?] = [
            "client_id": trip.id.uuidString,
            "vin": (trip.car?.serverVIN ?? trip.car?.vin).flatMap { $0.isEmpty || $0.hasPrefix("DEMO") ? nil : $0 },
            "started_at": iso.string(from: trip.start),
            "ended_at": iso.string(from: end),
            "distance_km": min(5000, trip.distanceKm),
            "max_speed_kmh": min(400, trip.maxSpeedKmh),
            "hard_brakes": trip.hardBrakes,
            "rapid_accels": trip.rapidAccels,
            "speeding_seconds": Int(trip.speedingSeconds),
            "phone_seconds": Int(trip.phoneSeconds),
            "score": trip.score,
        ]
        do {
            try await client.sendNoContent("POST", "/api/driving/trips", body: body)
            trip.uploaded = true
            if serverCopy { ServerCopy.markSent(trip.id.uuidString) }
            try? localStore.mainContext.save()
        } catch {
            // Tried again on the next refresh.
        }
    }

    private func uploadPendingTrips() async {
        let sent = ServerCopy.sentTrips
        let pending = (try? localStore.mainContext.fetch(FetchDescriptor<Trip>()))?
            .filter { $0.end != nil && (serverCopy ? !sent.contains($0.id.uuidString) : !$0.uploaded) } ?? []
        for trip in pending.prefix(20) { await upload(trip) }
    }

    /// A family member's driving report from the server.
    func drivingReport(userId: Int?) async -> DrivingReport? {
        if isDemo { return DrivingReport.demo }
        guard let client = familyClient else { return nil }
        let path = userId.map { "/api/driving/report?user_id=\($0)" } ?? "/api/driving/report"
        return try? await client.get(path)
    }

    /// A person's route on a day, from the server.
    func history(userId: Int, date: Date) async -> [CLLocationCoordinate2D] {
        (await historyDay(userId: userId, date: date))?.points.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
    }

    /// A person's route and stops for a day.
    func historyDay(userId: Int, date: Date) async -> HistoryDay? {
        if isDemo {
            let start = Calendar.current.startOfDay(for: date)
            // Two drives: to work in the morning, and home again after an errand.
            func drive(_ route: [[Double]], from: Double, to: Double) -> [HistoryDay.Point] {
                route.enumerated().map { i, p in
                    let t = start.addingTimeInterval((from + (to - from) * Double(i) / Double(max(1, route.count - 1))) * 3600)
                    return HistoryDay.Point(latitude: p[0], longitude: p[1], timestamp: t, speedKmh: 35 + Double((i * 17) % 40))
                }
            }
            let points = drive(DemoData.demoRoute, from: 7.5, to: 7.95) + drive(Array(DemoData.demoRoute.reversed()), from: 17.75, to: 18.2)
            let stops = [
                HistoryDay.Stop(latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, startedAt: start, endedAt: start.addingTimeInterval(7.5 * 3600), placeName: "Home"),
                HistoryDay.Stop(latitude: 39.7905, longitude: -86.1580, startedAt: start.addingTimeInterval(8 * 3600), endedAt: start.addingTimeInterval(16.5 * 3600), placeName: "Work"),
                HistoryDay.Stop(latitude: 39.7930, longitude: -86.1380, startedAt: start.addingTimeInterval(17 * 3600), endedAt: start.addingTimeInterval(17.75 * 3600), placeName: nil),
                HistoryDay.Stop(latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, startedAt: start.addingTimeInterval(18.2 * 3600), endedAt: min(Date(), start.addingTimeInterval(23.9 * 3600)), placeName: "Home"),
            ]
            return HistoryDay(points: points, stops: stops)
        }
        guard let client = familyClient else { return nil }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let offset = -TimeZone.current.secondsFromGMT(for: date) / 60
        let path = "/api/tracking/history?user_id=\(userId)&date=\(day.string(from: date))&tz_offset_minutes=\(offset)"
        return try? await client.get(path)
    }

    /// Circles on the family server.
    // MARK: - Family management

    /// Whether this person can invite people and change family alert settings.
    var isFamilyAdmin: Bool { isDemo || (profile?.isAdmin ?? false) }

    @ObservationIgnored private var demoCircles: [CircleInfo] = [
        CircleInfo(id: 1, name: "Family", members: [CircleMember(userId: 1, name: DemoData.alex.name), CircleMember(userId: 2, name: "Sam Rivera"), CircleMember(userId: 3, name: "Jordan Rivera")]),
    ]
    @ObservationIgnored private var demoAlerts = FamilyAlertSettings(speedAlertKmh: 0, notifySafetyAlerts: true, notifyLowBattery: true)
    private var demoPlaces: [Place] {
        DemoData.places
    }
    @ObservationIgnored private var demoRemoved: Set<Int> = []
    /// The demo family, with you shown by the name in your profile.
    private func demoLive() -> LiveResponse {
        DemoData.live(myName: profile?.name)
    }
    private var demoMembers: [FamilyMember] {
        [
            FamilyMember(userId: 1, name: profile?.name ?? "Alex Rivera", avatarUrl: nil, isAdmin: true, isYou: true, shareLocation: true, phones: 1),
            FamilyMember(userId: 2, name: "Sam Rivera", avatarUrl: nil, isAdmin: false, isYou: false, shareLocation: true, phones: 1),
            FamilyMember(userId: 3, name: "Jordan Rivera", avatarUrl: nil, isAdmin: false, isYou: false, shareLocation: true, phones: 0),
        ].filter { !demoRemoved.contains($0.userId) }
    }

    /// The server itself, running the family or keeping a copy (guest links
    /// work either way, since the server has this phone's spot).
    private func requireServer() throws -> APIClient {
        guard let client else { throw APIError(status: 0, message: "Connect your server first, in Settings.") }
        return client
    }

    private func requireClient() throws -> APIClient {
        guard let client = familyClient else { throw APIError(status: 0, message: "Sign in to your family first, in Settings.") }
        return client
    }

    func loadPlaces() async {
        if isDemo { if places.isEmpty { places = demoPlaces }; return }
        guard let client = familyClient else { places = cloud.places() + PhonePlaces.all; return }
        if let saved: [Place] = try? await client.get("/api/places") { places = saved }
    }

    func savePlace(_ place: Place, isNew: Bool) async throws {
        if isDemo {
            var copy = place
            if isNew { copy.id = (places.map(\.id).max() ?? 0) + 1; places.append(copy) }
            else if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = copy }
            return
        }
        if place.id < 0 || (usesCloud && !cloudReady) {
            // No iCloud yet: keep it on this phone; it moves up once there is.
            PhonePlaces.save(place)
            places = (usesCloud ? cloud.places() : places.filter { $0.id >= 0 }) + PhonePlaces.all
            return
        }
        if usesCloud { try await cloud.savePlace(place); places = cloud.places() + PhonePlaces.all; return }
        let client = try requireClient()
        let body: [String: Any?] = [
            "name": place.name, "latitude": place.latitude, "longitude": place.longitude,
            "radius_m": place.radiusM, "notify": place.notify,
            "alert_days": place.alertDays,
            "alert_start_min": place.alertStartMin,
            "alert_end_min": place.alertEndMin,
        ]
        let _: Place = isNew
            ? try await client.send("POST", "/api/places", body: body)
            : try await client.send("PUT", "/api/places/\(place.id)", body: body)
        await loadPlaces()
    }

    func deletePlace(_ place: Place) async throws {
        if isDemo { places.removeAll { $0.id == place.id }; return }
        if place.id < 0 {
            PhonePlaces.remove(place)
            places.removeAll { $0.id == place.id }
            return
        }
        if usesCloud { try await cloud.deletePlace(place); places = cloud.places() + PhonePlaces.all; return }
        try await requireClient().sendNoContent("DELETE", "/api/places/\(place.id)")
        await loadPlaces()
    }

    // MARK: - Who can see a vehicle

    /// Someone you can share a vehicle with, and whether it's shared with them.
    struct VehicleViewer: Identifiable, Hashable {
        /// Their iCloud name, or their server user number.
        let id: String
        let name: String
        var on: Bool
    }

    /// Everyone you could share this vehicle with.
    func vehicleViewers(_ car: Car) async throws -> [VehicleViewer] {
        if isDemo {
            return demoMembers.filter { !$0.isYou }.map {
                VehicleViewer(id: String($0.userId), name: $0.name, on: car.sharedWith.contains(String($0.userId)))
            }
        }
        if usesCloud {
            guard cloudReady else { throw CloudError("Sign in to iCloud to share a vehicle.") }
            return cloud.otherMembers().map { VehicleViewer(id: $0.user, name: $0.name, on: car.sharedWith.contains($0.user)) }
        }
        let client = try requireClient()
        guard let vin = car.serverVIN else {
            throw APIError(status: 0, message: "This vehicle isn't on your server yet. Try again in a minute.")
        }
        struct Users: Decodable { let users: [ServerPerson] }
        async let usersCall: Users = client.get("/api/auth/users/shareable")
        async let sharesCall: ServerShares = client.get("/api/family/vehicles/\(vin)/shares")
        let (users, shares) = try await (usersCall, sharesCall)
        let on = Set(shares.shares.map(\.user.id))
        car.sharedWith = on.sorted().map(String.init)
        return users.users.map { VehicleViewer(id: String($0.id), name: $0.displayName, on: on.contains($0.id)) }
    }

    /// Share this vehicle with someone, or stop.
    func setVehicleViewer(_ car: Car, _ viewer: VehicleViewer, on: Bool) async throws {
        var list = Set(car.sharedWith)
        if on { list.insert(viewer.id) } else { list.remove(viewer.id) }
        let context = store.mainContext
        if isDemo {
            car.sharedWith = list.sorted()
            try? context.save()
            return
        }
        if usesCloud {
            try await CarShares.setPeople(car, to: list.sorted(), cloud: cloud, context: context)
            // With a server copy, the website catches up too.
            if serverCopy, let client {
                await CarShares.mirrorToServer(app: self, client: client, context: context)
            }
            return
        }
        let client = try requireClient()
        guard let vin = car.serverVIN, let userId = Int(viewer.id) else { return }
        if on {
            let body: [String: Any?] = ["user_id": userId, "permission": "write"]
            do {
                let _: ServerShare = try await client.send("POST", "/api/family/vehicles/\(vin)/shares", body: body)
            } catch let error as APIError where error.status == 409 {
                // Already shared.
            }
        } else {
            let shares: ServerShares = try await client.get("/api/family/vehicles/\(vin)/shares")
            for share in shares.shares where share.user.id == userId {
                try await client.sendNoContent("DELETE", "/api/family/shares/\(share.id)")
            }
        }
        car.sharedWith = list.sorted()
        try? context.save()
    }

    /// A vehicle of yours is being deleted: stop sharing it too, so it
    /// leaves everyone else's garage.
    func vehicleDeleted(_ car: Car) {
        guard !isDemo, !car.isSharedWithMe else { return }
        if let zone = car.shareZone {
            let id = car.id
            Task { await CarShares.deleted(id, zone: zone, cloud: cloud) }
        }
        // Deleted here means deleted on your server and website too.
        if let vin = car.serverVIN, vin.count == 17, let client {
            var imported = Set(UserDefaults.standard.stringArray(forKey: "garage.imported") ?? [])
            imported.insert(vin) // never bring it back from the server
            UserDefaults.standard.set(Array(imported), forKey: "garage.imported")
            vehicles.removeAll { $0.vin == vin }
            Task {
                do {
                    try await client.sendNoContent("DELETE", "/api/vehicles/\(vin)")
                } catch let error as APIError where error.status == 404 {
                    // Already gone.
                } catch {}
            }
        }
    }

    /// Delete a vehicle that's only on the server (and its records).
    func deleteServerVehicle(_ vin: String) async {
        guard let client else { return }
        do {
            try await client.sendNoContent("DELETE", "/api/vehicles/\(vin)")
        } catch let error as APIError where error.status == 404 {
            // Already gone.
        } catch {
            return
        }
        vehicles.removeAll { $0.vin == vin }
    }

    func members() async throws -> [FamilyMember] {
        if isDemo { return demoMembers }
        if usesCloud { return cloud.members() }
        return try await requireClient().get("/api/app/members")
    }

    /// Take someone out of the family completely: every group, and they stop seeing everyone.
    func removeFromFamily(_ member: FamilyMember) async throws {
        if isDemo {
            demoRemoved.insert(member.userId)
            demoCircles = demoCircles.map { c in
                CircleInfo(id: c.id, name: c.name, members: c.members.filter { $0.userId != member.userId }, sharing: c.sharing, endsAt: c.endsAt)
            }
            return
        }
        if usesCloud {
            try await cloud.removeEverywhere(member.userId)
            await refresh()
            return
        }
        try await requireClient().sendNoContent("DELETE", "/api/app/members/\(member.userId)")
        await refresh()
    }

    // MARK: - Who gets mine

    private struct PicksOut: Decodable { let picks: [String: [Int]] }

    /// The people you picked to get one kind of your alerts (empty = everyone).
    func alertPicks(_ category: String) async -> [Int] {
        if isDemo { return AlertPicks.picks(for: "demo.\(category)") }
        if let client = familyClient, let got: PicksOut = try? await client.get("/api/alerts/recipients") {
            let ids = got.picks[category] ?? []
            AlertPicks.set(ids, for: category)
            return ids
        }
        return AlertPicks.picks(for: category)
    }

    func saveAlertPicks(_ ids: [Int], for category: String) async throws {
        if isDemo { AlertPicks.set(ids, for: "demo.\(category)"); return }
        AlertPicks.set(ids, for: category)
        if let client = familyClient {
            let _: PicksOut = try await client.send("PUT", "/api/alerts/recipients", body: ["picks": [category: ids]])
        }
    }

    /// Which group a new invite is for (the one you're looking at).
    var inviteGroup: Int?

    /// Invite someone new by name, or make a new join code for someone already in the family.
    func invite(name: String? = nil, userId: Int? = nil, role: String? = nil) async throws -> Invite {
        if isDemo {
            return Invite(userId: userId ?? 9, name: name ?? "Jordan Rivera", code: "DEMO2345", expiresIn: 172_800,
                          link: "https://www.icloud.com/share/0DemoRiveraFamily", groupName: "Rivera family")
        }
        if usesCloud {
            // An iCloud invite to your group (works until you remove them), plus
            // a short code that points at it, for typing in or reading aloud.
            let url = try await cloud.inviteLink(for: inviteGroup)
            let code = Self.makeInviteCode()
            let posted = (try? await CloudFamily.postInviteCode(code, link: url.absoluteString)) != nil
            let groups = cloud.circles()
            let group = groups.first { $0.id == inviteGroup }?.name ?? groups.first?.name
            return Invite(userId: userId ?? 0, name: name ?? "them", code: posted ? code : "", expiresIn: 172_800,
                          link: url.absoluteString, groupName: group)
        }
        var body: [String: Any?] = [:]
        if let name { body["name"] = name }
        if let userId { body["user_id"] = userId }
        if let role { body["role"] = role }
        if let inviteGroup { body["circle_id"] = inviteGroup }
        let invite: Invite = try await requireClient().send("POST", "/api/app/invite", body: body)
        // Also leave the code in iCloud with the server's address, so the
        // person can just type the code. No server address to type.
        if CloudFamily.isEntitled, let serverURL, let link = pairLink(server: serverURL, code: invite.code) {
            try? await CloudFamily.postInviteCode(invite.code.uppercased().filter { $0.isLetter || $0.isNumber },
                                                  link: link.absoluteString)
        }
        return invite
    }

    private func pairLink(server: URL, code: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "garagetracker"
        parts.host = "pair"
        parts.queryItems = [URLQueryItem(name: "server", value: server.absoluteString), URLQueryItem(name: "code", value: code)]
        return parts.url
    }

    /// Add someone who only has a cellular Apple Watch. Their watch shows a
    /// QR code (garagetracker://watch?id=…); this phone scans it and leaves
    /// the group's invite where only that watch knows to look. The watch
    /// picks it up, joins, and shares its location like a phone.
    func linkWatch(code: String, name: String) async throws {
        guard let url = URL(string: code), url.scheme == "garagetracker", url.host == "watch",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              id.count >= 16
        else { throw WatchLinkError.notAWatchCode }
        if isDemo { return }
        let made = try await invite(name: name)
        guard let link = inviteLink(made) else { throw WatchLinkError.noInvite }
        try await CloudFamily.postWatchInvite(pairId: id, invite: link.absoluteString, name: name)
    }

    enum WatchLinkError: LocalizedError {
        case notAWatchCode, noInvite
        var errorDescription: String? {
            switch self {
            case .notAWatchCode: return "That isn't the code from GarageTracker on an Apple Watch. Open GarageTracker on the watch and scan the code it shows."
            case .noInvite: return "Couldn't make an invite for the watch. Try again in a moment."
            }
        }
    }

    /// Eight letters and numbers that are hard to mix up (no 0/O, 1/I/L).
    nonisolated static func makeInviteCode() -> String {
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in letters.randomElement()! })
    }

    /// Someone typed an invite code (no server): find that family's invite and join.
    func joinWithCode(_ text: String) async throws {
        let code = text.uppercased().filter { $0.isLetter || $0.isNumber }
        guard code.count == 8 else { throw CloudError("Invite codes are 8 letters and numbers, like ABCD-2345.") }
        if code == "DEMO2345" { startDemo(); return }
        // Invite codes live in iCloud. Touching iCloud on a copy that isn't
        // set up for it would stop the app, so say so plainly instead.
        guard CloudFamily.isEntitled else {
            throw CloudError("This copy of GarageTracker can't use iCloud. If their family uses its own server, type its address too.")
        }
        guard let link = try await CloudFamily.lookupInviteCode(code), let url = URL(string: link) else {
            throw CloudError("That code didn't work. Check it, or ask them to send a new invite.")
        }
        // A family on its own server: the code carries its address.
        if let pair = Self.parsePairLink(url) {
            try await joinServer(code: pair.code, server: pair.server.absoluteString)
            return
        }
        let metadata = try await cloud.container.shareMetadata(for: url)
        acceptInvite(metadata)
    }

    /// A link that opens nicely anywhere: a web page with the app's icon that
    /// hands off to the app (server), or the iCloud invite itself.
    func shareLink(_ invite: Invite) -> URL? {
        if let link = invite.link { return URL(string: link) }
        guard let server = isDemo ? URL(string: "https://garage.example.com") : serverURL else { return nil }
        var parts = URLComponents(url: server.appendingPathComponent("join"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "code", value: invite.code)]
        if let group = invite.groupName { parts?.queryItems?.append(URLQueryItem(name: "name", value: group)) }
        return parts?.url
    }

    /// The link (and QR code) a family member opens to join.
    func inviteLink(_ invite: Invite) -> URL? {
        if let link = invite.link { return URL(string: link) }
        if invite.code.hasPrefix("https://") { return URL(string: invite.code) }
        guard let server = isDemo ? URL(string: "https://garage.example.com") : serverURL else { return nil }
        var parts = URLComponents()
        parts.scheme = "garagetracker"
        parts.host = "pair"
        parts.queryItems = [
            URLQueryItem(name: "server", value: server.absoluteString),
            URLQueryItem(name: "code", value: invite.code),
        ]
        return parts.url
    }

    func saveCircle(id: Int?, name: String, sharing: String? = nil, endsAt: Date?? = nil) async throws -> CircleInfo {
        if isDemo {
            if let id, let i = demoCircles.firstIndex(where: { $0.id == id }) {
                var next = CircleInfo(id: id, name: name, members: demoCircles[i].members)
                next.sharing = sharing ?? demoCircles[i].sharing
                next.endsAt = endsAt ?? demoCircles[i].endsAt
                demoCircles[i] = next
                return next
            }
            // A new group starts with just you; invite people into it.
            var made = CircleInfo(id: (demoCircles.map(\.id).max() ?? 0) + 1, name: name,
                                  members: [CircleMember(userId: 1, name: profile?.name ?? "Alex Rivera")])
            made.sharing = sharing
            made.endsAt = endsAt ?? nil
            demoCircles.append(made)
            return made
        }
        if usesCloud {
            if let id {
                try await cloud.renameGroup(id, to: name)
            } else {
                let made = try await cloud.createGroup(named: name)
                return cloud.circles().first { $0.id == made } ?? CircleInfo(id: made, name: name, members: [])
            }
            return cloud.circles().first { $0.id == id } ?? CircleInfo(id: id ?? 0, name: name, members: [])
        }
        let client = try requireClient()
        var body: [String: Any?] = ["name": name]
        if let sharing { body["sharing"] = sharing }
        if let endsAt { body.updateValue(endsAt.map { ISO8601DateFormatter().string(from: $0) }, forKey: "ends_at") }
        if let id { return try await client.send("PUT", "/api/circles/\(id)", body: body) }
        return try await client.send("POST", "/api/circles", body: body)
    }

    func leaveCircle(_ circle: CircleInfo) async throws {
        guard let me = profile?.userId else { return }
        if isDemo { demoCircles.removeAll { $0.id == circle.id }; return }
        if usesCloud { try await cloud.deleteOrLeave(circle.id); return }
        let _: CircleInfo = try await requireClient().send("DELETE", "/api/circles/\(circle.id)/members/\(me)", body: [:])
    }

    // MARK: - Tabs

    enum Tab: Hashable { case map, garage, drive }
    var selectedTab: Tab = .map

    // MARK: - Pets

    @ObservationIgnored private var demoPets: [Pet] = [Pet(id: 1, name: "Biscuit", kind: "dog", description: "Red collar with a bone tag")]
    @ObservationIgnored private var demoRoutines: [PetRoutine] = [
        PetRoutine(id: 1, petId: 1, title: "Morning walk", minute: 7 * 60, days: "1111111", notes: "", enabled: true),
        PetRoutine(id: 2, petId: 1, title: "Dinner", minute: 18 * 60, days: "1111111", notes: "1 cup of dry food", enabled: true),
    ]
    @ObservationIgnored private var demoItems: [TrackedItem] = [
        TrackedItem(id: 1, name: "Truck keys", icon: "keys", latitude: DemoData.home.latitude, longitude: DemoData.home.longitude, seenAt: Date().addingTimeInterval(-3600)),
    ]
    // Without a family server, pets, routines and items live on this phone.
    private var isLocalOnly: Bool { isDemo || client == nil }
    @ObservationIgnored private var localLoaded = false

    private func loadLocal() {
        localLoaded = true
        let d = UserDefaults.standard
        let decoder = JSONDecoder()
        demoPets = d.data(forKey: "local.pets").flatMap { try? decoder.decode([Pet].self, from: $0) } ?? []
        demoRoutines = d.data(forKey: "local.routines").flatMap { try? decoder.decode([PetRoutine].self, from: $0) } ?? []
        demoItems = d.data(forKey: "local.items").flatMap { try? decoder.decode([TrackedItem].self, from: $0) } ?? []
    }

    private func saveLocal() {
        guard !isDemo else { return }
        let d = UserDefaults.standard
        let encoder = JSONEncoder()
        d.set(try? encoder.encode(demoPets), forKey: "local.pets")
        d.set(try? encoder.encode(demoRoutines), forKey: "local.routines")
        d.set(try? encoder.encode(demoItems), forKey: "local.items")
    }

    private(set) var pets: [Pet] = []
    private(set) var items: [TrackedItem] = []

    func loadPetsAndItems() async {
        if isLocalOnly {
            if !isDemo && !localLoaded { loadLocal() }
            pets = demoPets
            items = demoItems
            return
        }
        guard let client = familyClient else { return }
        if let found: [Pet] = try? await client.get("/api/pets") { pets = found }
        if let found: [TrackedItem] = try? await client.get("/api/items") { items = found }
    }

    private func petBody(_ pet: Pet) -> [String: Any?] {
        [
            "name": pet.name, "kind": pet.kind, "description": pet.description, "breed": pet.breed,
            "color": pet.color, "weight_kg": pet.weightKg, "sex": pet.sex, "birthday": pet.birthday,
        ]
    }

    @discardableResult
    func savePet(_ pet: Pet, isNew: Bool, photo: Data? = nil) async throws -> Pet {
        if isLocalOnly {
            var copy = pet
            if isNew { copy.id = (demoPets.map(\.id).max() ?? 0) + 1; demoPets.append(copy) }
            else if let i = demoPets.firstIndex(where: { $0.id == pet.id }) { demoPets[i] = copy }
            // No server: the photo stays on this phone.
            if let photo, let jpeg = UIImage(data: photo)?.jpegData(compressionQuality: 0.85) {
                try? jpeg.write(to: PetAvatar.localPhoto(copy.id))
                let defaults = UserDefaults.standard
                defaults.set(defaults.integer(forKey: PetAvatar.versionKey) + 1, forKey: PetAvatar.versionKey)
            }
            pets = demoPets
            saveLocal()
            return copy
        }
        let client = try requireClient()
        var saved: Pet = isNew
            ? try await client.send("POST", "/api/pets", body: petBody(pet))
            : try await client.send("PUT", "/api/pets/\(pet.id)", body: petBody(pet))
        if let photo, let jpeg = UIImage(data: photo)?.jpegData(compressionQuality: 0.85) {
            saved = try await client.upload("/api/pets/\(saved.id)/photo", file: jpeg, filename: "pet.jpg", mime: "image/jpeg")
        }
        await loadPetsAndItems()
        return saved
    }

    func deletePet(_ pet: Pet) async throws {
        if isLocalOnly { demoPets.removeAll { $0.id == pet.id }; pets = demoPets; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/pets/\(pet.id)")
        await loadPetsAndItems()
    }

    func setPetLost(_ pet: Pet, lost: Bool) async throws {
        if isLocalOnly {
            let spot = lost ? await safety.currentLocation() : nil
            if let i = demoPets.firstIndex(where: { $0.id == pet.id }) {
                demoPets[i].lostSince = lost ? Date() : nil
                demoPets[i].lostLatitude = spot?.coordinate.latitude
                demoPets[i].lostLongitude = spot?.coordinate.longitude
            }
            pets = demoPets
            saveLocal()
            // Pets are kept on this phone; the family only hears about one
            // when it goes missing (and when it's back).
            if usesCloud && !isDemo {
                let first = cloud.myName.split(separator: " ").first.map(String.init) ?? "Someone"
                if lost {
                    let near = (spot == nil ? nil : await SafetyCenter.addressLine(for: spot!))
                    if let problem = await cloud.sendAlert(
                        kind: "pet_lost", title: "\(pet.name) is missing",
                        body: "\(first)'s \(pet.kind) \(pet.name)\(pet.color.isEmpty ? "" : " (\(pet.color))") is missing\(near.map { ", last seen near \($0)" } ?? ""). Keep an eye out.",
                        category: "pets", location: spot
                    ) { throw CloudError(problem) }
                } else {
                    _ = await cloud.sendAlert(kind: "pet_found", title: "\(pet.name) is home safe",
                                              body: "\(first) found \(pet.name). Thanks for looking!", category: "pets")
                }
            }
            return
        }
        let client = try requireClient()
        if lost {
            let spot = await safety.currentLocation()
            let _: Pet = try await client.send("POST", "/api/pets/\(pet.id)/lost", body: [
                "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude,
            ])
        } else {
            let _: Pet = try await client.send("POST", "/api/pets/\(pet.id)/found", body: [:])
        }
        await loadPetsAndItems()
    }

    func routines(for pet: Pet) async -> [PetRoutine] {
        if isLocalOnly { return demoRoutines.filter { $0.petId == pet.id } }
        return (try? await requireClient().get("/api/pets/\(pet.id)/routines")) ?? []
    }

    func saveRoutine(_ routine: PetRoutine, isNew: Bool) async throws {
        if isLocalOnly {
            var copy = routine
            if isNew { copy.id = (demoRoutines.map(\.id).max() ?? 0) + 1; demoRoutines.append(copy) }
            else if let i = demoRoutines.firstIndex(where: { $0.id == routine.id }) { demoRoutines[i] = copy }
            saveLocal()
            return
        }
        let body: [String: Any?] = [
            "title": routine.title, "minute": routine.minute, "days": routine.days,
            "notes": routine.notes, "enabled": routine.enabled,
        ]
        let client = try requireClient()
        let _: PetRoutine = isNew
            ? try await client.send("POST", "/api/pets/\(routine.petId)/routines", body: body)
            : try await client.send("PUT", "/api/pets/\(routine.petId)/routines/\(routine.id)", body: body)
    }

    func deleteRoutine(_ routine: PetRoutine) async throws {
        if isLocalOnly { demoRoutines.removeAll { $0.id == routine.id }; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/pets/\(routine.petId)/routines/\(routine.id)")
    }

    // MARK: - Items

    @discardableResult
    func saveItem(_ item: TrackedItem, isNew: Bool) async throws -> TrackedItem {
        if isLocalOnly {
            var copy = item
            if isNew { copy.id = (demoItems.map(\.id).max() ?? 0) + 1; demoItems.append(copy) }
            else if let i = demoItems.firstIndex(where: { $0.id == item.id }) { demoItems[i] = copy }
            items = demoItems
            saveLocal()
            return copy
        }
        let client = try requireClient()
        let body: [String: Any?] = ["name": item.name, "icon": item.icon]
        let saved: TrackedItem = isNew
            ? try await client.send("POST", "/api/items", body: body)
            : try await client.send("PUT", "/api/items/\(item.id)", body: body)
        await loadPetsAndItems()
        return saved
    }

    func deleteItem(_ item: TrackedItem) async throws {
        if isLocalOnly { demoItems.removeAll { $0.id == item.id }; items = demoItems; saveLocal(); return }
        try await requireClient().sendNoContent("DELETE", "/api/items/\(item.id)")
        await loadPetsAndItems()
    }

    /// Mark where an item is (here and now), from this phone.
    /// Items are kept on this phone. Ask the family to help find one: they get
    /// an alert with where it was last seen.
    func askHelpFinding(_ item: TrackedItem) async throws {
        if isDemo { return }
        let first = (usesCloud ? cloud.myName : profile?.name ?? "Someone").split(separator: " ").first.map(String.init) ?? "Someone"
        let spot = item.coordinate.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let near = spot == nil ? nil : await SafetyCenter.addressLine(for: spot!)
        let body = "\(first) can't find their \(item.name.lowercased())\(near.map { ". Last seen near \($0)" } ?? ""). Keep an eye out."
        if usesCloud {
            if let problem = await cloud.sendAlert(kind: "item_lost", title: "Help find \(first)'s \(item.name.lowercased())",
                                                   body: body, category: "pets", location: spot) {
                throw CloudError(problem)
            }
        }
    }

    func markItem(_ item: TrackedItem, at spot: CLLocationCoordinate2D) async throws {
        if isLocalOnly {
            if let i = demoItems.firstIndex(where: { $0.id == item.id }) {
                demoItems[i].latitude = spot.latitude
                demoItems[i].longitude = spot.longitude
                demoItems[i].seenAt = Date()
            }
            items = demoItems
            saveLocal()
            return
        }
        let _: TrackedItem = try await requireClient().send("POST", "/api/items/\(item.id)/here", body: [
            "latitude": spot.latitude, "longitude": spot.longitude,
        ])
        await loadPetsAndItems()
    }

    func itemTracker(_ item: TrackedItem) async throws -> ItemTrackerSetup {
        if isDemo { return ItemTrackerSetup(serverUrl: "https://garage.example.com/api/v1/traccar", identifier: "DEMO-TRACKER-1234") }
        let setup: ItemTrackerSetup = try await requireClient().send("POST", "/api/items/\(item.id)/tracker", body: [:])
        await loadPetsAndItems()
        return setup
    }

    // MARK: - Ringing

    /// Ring someone's phone. Returns the request's id, for stopping it.
    @discardableResult
    func ring(_ userId: Int) async throws -> Int? {
        if isDemo { return -1 }
        if usesCloud {
            if let problem = await cloud.sendAlert(kind: "ring", title: "Ring", category: "ring", to: [userId]) {
                throw CloudError(problem)
            }
            return cloud.myLatestRing()
        }
        let event: SafetyEvent = try await requireClient().send("POST", "/api/safety/ring", body: ["user_id": userId])
        return event.id
    }

    /// Whether the person being rung has stopped it from their phone.
    func ringStopped(_ id: Int?) async -> Bool {
        guard let id, !isDemo else { return false }
        if usesCloud {
            await cloud.refresh()
            return cloud.safetyEvents(hours: 1).first { $0.id == id }?.resolvedAt != nil
        }
        let events: [SafetyEvent]? = try? await requireClient().get("/api/safety/events?hours=1")
        return events?.first { $0.id == id }?.resolvedAt != nil
    }

    /// Stop a ring you started.
    func stopRing(_ id: Int?) async {
        guard let id, !isDemo else { return }
        if usesCloud {
            await cloud.resolve(id)
            return
        }
        let _: SafetyEvent? = try? await requireClient().send("POST", "/api/safety/events/\(id)/ok", body: [:])
    }

    // MARK: - Driving reports and suggestions

    func familyWeek(weeksAgo: Int) async -> FamilyWeek? {
        if isDemo { return DemoData.familyWeek(weeksAgo: weeksAgo) }
        guard let client = familyClient else { return nil }
        return try? await client.get("/api/driving/family?weeks_ago=\(weeksAgo)")
    }

    func placeSuggestions() async -> [PlaceSuggestion] {
        if isDemo { return [PlaceSuggestion(latitude: 39.7860, longitude: -86.1450, days: 5, names: ["Sam Rivera"])] }
        guard let client = familyClient else { return localPlaceSuggestions() }
        return (try? await client.get("/api/places/suggestions")) ?? []
    }

    /// Without a server: spots this phone's drives keep ending at (3 or more
    /// different days in the last 30) that aren't saved places yet.
    private func localPlaceSuggestions() -> [PlaceSuggestion] {
        let since = Date().addingTimeInterval(-30 * 86_400)
        let trips = (try? localStore.mainContext.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.start > since }))) ?? []
        var spots: [(coordinate: CLLocation, days: Set<Date>)] = []
        for trip in trips {
            guard trip.end != nil, let last = trip.route.last, last.count >= 2 else { continue }
            let here = CLLocation(latitude: last[0], longitude: last[1])
            let day = Calendar.current.startOfDay(for: trip.start)
            if let i = spots.firstIndex(where: { $0.coordinate.distance(from: here) < 150 }) {
                spots[i].days.insert(day)
            } else {
                spots.append((here, [day]))
            }
        }
        let saved = places.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let me = profile?.name ?? "You"
        return spots
            .filter { spot in spot.days.count >= 3 && !saved.contains(where: { $0.distance(from: spot.coordinate) < 200 }) }
            .sorted { $0.days.count > $1.days.count }
            .prefix(3)
            .map { PlaceSuggestion(latitude: $0.coordinate.coordinate.latitude, longitude: $0.coordinate.coordinate.longitude, days: $0.days.count, names: [me]) }
    }

    func setCircleMember(_ circle: CircleInfo, member: FamilyMember, inCircle: Bool) async throws -> CircleInfo {
        if isDemo {
            guard let i = demoCircles.firstIndex(where: { $0.id == circle.id }) else { return circle }
            var list = demoCircles[i].members.filter { $0.userId != member.userId }
            if inCircle { list.append(CircleMember(userId: member.userId, name: member.name)) }
            demoCircles[i] = CircleInfo(id: circle.id, name: circle.name, members: list)
            return demoCircles[i]
        }
        if usesCloud {
            try await cloud.setHidden(circle.id, person: member.userId, hidden: !inCircle)
            return cloud.circles().first { $0.id == circle.id } ?? circle
        }
        let client = try requireClient()
        if inCircle {
            return try await client.send("POST", "/api/circles/\(circle.id)/members", body: ["user_id": member.userId])
        }
        return try await client.send("DELETE", "/api/circles/\(circle.id)/members/\(member.userId)", body: [:])
    }

    func deleteCircle(_ circle: CircleInfo) async throws {
        if isDemo { demoCircles.removeAll { $0.id == circle.id }; return }
        if usesCloud { try await cloud.deleteOrLeave(circle.id); return }
        try await requireClient().sendNoContent("DELETE", "/api/circles/\(circle.id)")
    }

    func alertSettings() async throws -> FamilyAlertSettings {
        if isDemo { return demoAlerts }
        return try await requireClient().get("/api/safety/settings")
    }

    func saveAlertSettings(_ settings: FamilyAlertSettings) async throws {
        if isDemo { demoAlerts = settings; return }
        let _: FamilyAlertSettings = try await requireClient().send("PUT", "/api/safety/settings", body: settings.body)
    }

    // MARK: - Privacy: pause, area only, guest links, who looked

    @ObservationIgnored private var demoPrivacy = PrivacyState()
    @ObservationIgnored private var demoLinks: [GuestLink] = []
    @ObservationIgnored private var demoRules: [ArrivalRule] = [
        ArrivalRule(id: 1, userId: 3, placeId: 3, kind: "arrive_by", days: "1111100", minute: 8 * 60, enabled: true, personName: "Jordan Rivera", placeName: "School"),
        ArrivalRule(id: 2, userId: 3, placeId: 1, kind: "be_at", days: "1111111", minute: 22 * 60, enabled: true, personName: "Jordan Rivera", placeName: "Home"),
    ]

    func privacyState() async throws -> PrivacyState {
        if isDemo { return demoPrivacy }
        return try await requireClient().get("/api/privacy/me")
    }

    /// what: "pause" or "area". minutes: 0 = stop now, -1 = until turned back on.
    func setPrivacy(_ what: String, minutes: Int) async throws -> PrivacyState {
        if isDemo {
            let until: Date? = minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : nil
            if what == "pause" {
                demoPrivacy.paused = minutes != 0
                demoPrivacy.pausedUntil = until
            } else {
                demoPrivacy.approximate = minutes != 0
                demoPrivacy.approxUntil = until
            }
            return demoPrivacy
        }
        let state: PrivacyState = try await requireClient().send("POST", "/api/privacy/me", body: ["what": what, "minutes": minutes])
        await refresh()
        return state
    }

    func whoLooked(days: Int = 7) async throws -> [LocationViewer] {
        if isDemo {
            return [
                LocationViewer(userId: 2, name: "Sam Rivera", avatarUrl: nil, lastAt: Date().addingTimeInterval(-600), times: 4),
                LocationViewer(userId: 3, name: "Jordan Rivera", avatarUrl: nil, lastAt: Date().addingTimeInterval(-7_200), times: 1),
            ]
        }
        return try await requireServer().get("/api/privacy/views?days=\(days)")
    }

    func guestLinks() async throws -> [GuestLink] {
        if isDemo { return demoLinks.filter { $0.expiresAt > Date() } }
        return try await requireServer().get("/api/privacy/links")
    }

    /// Make a guest link; returns it with the full web address to send.
    func makeGuestLink(hours: Double, label: String) async throws -> (GuestLink, URL) {
        if isDemo {
            let link = GuestLink(id: (demoLinks.map(\.id).max() ?? 0) + 1, label: label, createdAt: Date(), expiresAt: Date().addingTimeInterval(hours * 3600), path: "/share/demo")
            demoLinks.append(link)
            return (link, URL(string: "https://garage.example.com/share/demo")!)
        }
        let link: GuestLink = try await requireServer().send("POST", "/api/privacy/links", body: ["hours": hours, "label": label])
        guard let path = link.path, let server = serverURL,
              let url = URL(string: path, relativeTo: server)?.absoluteURL else {
            throw APIError(status: 0, message: "The server didn't send a link.")
        }
        return (link, url)
    }

    func stopGuestLink(_ link: GuestLink) async throws {
        if isDemo { demoLinks.removeAll { $0.id == link.id }; return }
        try await requireServer().sendNoContent("DELETE", "/api/privacy/links/\(link.id)")
    }

    // MARK: - Arrival and curfew alerts

    func arrivalRules() async throws -> [ArrivalRule] {
        if isDemo { return demoRules }
        return try await requireClient().get("/api/arrival-rules")
    }

    func saveArrivalRule(_ rule: ArrivalRule, isNew: Bool) async throws {
        if isDemo {
            var copy = rule
            copy.personName = (try? await members())?.first { $0.userId == rule.userId }?.name ?? rule.personName
            copy.placeName = places.first { $0.id == rule.placeId }?.name ?? rule.placeName
            if isNew {
                copy.id = (demoRules.map(\.id).max() ?? 0) + 1
                demoRules.append(copy)
            } else if let i = demoRules.firstIndex(where: { $0.id == rule.id }) {
                demoRules[i] = copy
            }
            return
        }
        let body: [String: Any?] = [
            "user_id": rule.userId, "place_id": rule.placeId, "kind": rule.kind,
            "days": rule.days, "minute": rule.minute, "enabled": rule.enabled,
        ]
        let _: ArrivalRule = isNew
            ? try await requireClient().send("POST", "/api/arrival-rules", body: body)
            : try await requireClient().send("PUT", "/api/arrival-rules/\(rule.id)", body: body)
    }

    func deleteArrivalRule(_ rule: ArrivalRule) async throws {
        if isDemo { demoRules.removeAll { $0.id == rule.id }; return }
        try await requireClient().sendNoContent("DELETE", "/api/arrival-rules/\(rule.id)")
    }

    func circles() async -> [CircleInfo] {
        if isDemo {
            // You show up by the name in your profile.
            let me = profile?.name ?? DemoData.alex.name
            return demoCircles.map { c in
                CircleInfo(id: c.id, name: c.name, members: c.members.map { $0.userId == 1 ? CircleMember(userId: 1, name: me) : $0 },
                           sharing: c.sharing, endsAt: c.endsAt)
            }
        }
        guard let client = familyClient else { return cloud.circles() }
        return (try? await client.get("/api/circles")) ?? []
    }

    /// Use a picture as your map icon. Shown at your spot on the map, and to
    /// your family when a server is connected.
    func setMyMapIcon(_ data: Data) async throws {
        guard let png = MyMapIcon.save(data) else {
            throw APIError(status: 0, message: "That picture couldn't be read.")
        }
        myMapIcon = UIImage(data: png)
        if let client, !isDemo {
            let saved: Profile = try await client.upload("/api/profile/me/marker-image", file: png, filename: "map-icon.png", mime: "image/png")
            if !serverCopy { profile = saved }
        }
    }

    /// Your profile photo: saved here, and sent to your family server.
    func setMyPhoto(_ data: Data) async throws {
        guard let jpeg = MyPhoto.save(data) else {
            throw APIError(status: 0, message: "That photo couldn't be read.")
        }
        myPhoto = UIImage(data: jpeg)
        if let client, !isDemo {
            let saved: Profile = try await client.upload("/api/profile/me/avatar", file: jpeg, filename: "photo.jpg", mime: "image/jpeg")
            if !serverCopy { profile = saved }
        }
    }

    func removeMyPhoto() async {
        MyPhoto.remove()
        myPhoto = nil
        if let client, !isDemo {
            let saved: Profile? = try? await client.send("DELETE", "/api/profile/me/avatar", body: [:])
            if !serverCopy, let saved { profile = saved }
        }
    }

    /// How you look on the map, for your family server.
    func setMarker(style: String, icon: String, color: String?) async throws {
        guard let client, !isDemo else { return }
        let saved: Profile = try await client.send("PUT", "/api/profile/me/marker", body: [
            "marker_style": style, "marker_icon": icon, "marker_color": color,
        ])
        if !serverCopy { profile = saved }
    }

    func removeMyMapIcon() async {
        MyMapIcon.remove()
        myMapIcon = nil
        if let client, !isDemo {
            let saved: Profile? = try? await client.send("DELETE", "/api/profile/me/marker-image", body: [:])
            if !serverCopy, let saved { profile = saved }
        }
    }

    /// The website address for something ("/vehicles/VIN"), to open in Safari.
    func webURL(_ path: String = "") -> URL? {
        guard let serverURL else { return nil }
        return URL(string: serverURL.absoluteString + path)
    }

    /// A photo from the server, signed in, cached for this run.
    func image(_ path: String?) async -> UIImage? {
        guard let path, !path.isEmpty, let client else { return nil }
        if let cached = images.object(forKey: path as NSString) { return cached }
        guard let data = try? await client.data(path), let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }

    // MARK: - Lookups for the screens

    func vehicle(_ vin: String) -> GarageVehicle? { vehicles.first { $0.vin == vin } }

    func position(_ vin: String) -> LivePosition? { live.positions.first { $0.vin == vin } }

    func driver(for vin: String) -> Driver? { live.drivers[vin] ?? position(vin)?.driver }

    /// People to draw on the map: always one icon per person, like Life360.
    var peopleOnMap: [LivePerson] { live.people }
}

/// Great-circle distance in meters, without making CLLocation objects.
enum CLLocationShim {
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180
        let dLat = (lat2 - lat1) * r
        let dLon = (lon2 - lon1) * r
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * r) * cos(lat2 * r) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}
