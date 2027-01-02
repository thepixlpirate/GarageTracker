import CoreLocation
import UIKit
import Foundation
import MapKit
import Observation
import UserNotifications

/// A safety alert from the family server.
struct SafetyEvent: Decodable, Identifiable, Hashable {
    let id: Int
    let userId: Int
    let name: String
    let avatarUrl: String?
    let kind: String
    let latitude: Double?
    let longitude: Double?
    let message: String
    let createdAt: Date
    let resolvedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, latitude, longitude, message
        case userId = "user_id"
        case avatarUrl = "avatar_url"
        case createdAt = "created_at"
        case resolvedAt = "resolved_at"
    }

    var isUrgent: Bool {
        // Stays until the person who sent it says they're OK.
        (kind == "sos" || kind == "crash") && resolvedAt == nil
    }

    var title: String {
        switch kind {
        case "sos": return "\(name) needs help (SOS)"
        case "crash": return "\(name): possible crash"
        case "checkin": return "\(name) is safe"
        case "low_battery": return "\(name)'s phone battery is low"
        case "speeding": return "\(name) was speeding"
        case "ring": return "\(name) rang a phone"
        default: return name
        }
    }

    var symbol: String {
        switch kind {
        case "sos", "crash": return "exclamationmark.triangle.fill"
        case "checkin": return "checkmark.shield.fill"
        case "low_battery": return "battery.25percent"
        case "speeding": return "gauge.with.dots.needle.100percent"
        default: return "bell"
        }
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return .init(latitude: latitude, longitude: longitude)
    }
}

/// Someone to text in an emergency (kept on this phone).
struct EmergencyContact: Codable, Hashable, Identifiable {
    var id: String { phone }
    let name: String
    let phone: String
}

/// SOS, crash alerts and the family's safety alerts.
@MainActor
@Observable
final class SafetyCenter {
    private(set) var events: [SafetyEvent] = []
    private(set) var contacts: [EmergencyContact] = []
    /// A possible crash waiting for "I'm OK": when it happened.
    private(set) var crashAt: Date?
    private(set) var lastSent: SafetyEvent?
    /// The SOS sent to the server's copy, to mark it safe there too.
    @ObservationIgnored private var serverCopyEventId: Int?

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var seen = Set<Int>()
    /// Someone in the family is ringing this phone (their name), so it can be found.
    var ringingFrom: String?
    /// Which ring request is playing, so the sender can stop it.
    @ObservationIgnored private(set) var ringingId: Int?
    /// Someone else's SOS or crash alert, shown full screen until you close it.
    var incomingSOS: SafetyEvent?
    /// "Sam is safe": their alert was cancelled.
    var safeNow: String?
    /// Alerts you've closed, so they don't open again.
    @ObservationIgnored private var closedAlerts: Set<Int> = Set(UserDefaults.standard.array(forKey: "sos.closed") as? [Int] ?? [])

    /// Stop a ring on this phone, and let whoever started it know.
    func stopRingHere() {
        PhoneRinger.shared.stop()
        ringingFrom = nil
        let id = ringingId
        ringingId = nil
        Task { await app?.stopRing(id) }
    }

    func closeIncoming() {
        if let id = incomingSOS?.id {
            closedAlerts.insert(id)
            UserDefaults.standard.set(Array(closedAlerts.suffix(200)), forKey: "sos.closed")
        }
        PhoneRinger.shared.stop()
        incomingSOS = nil
    }
    @ObservationIgnored private var crashTask: Task<Void, Never>?
    @ObservationIgnored private var lastCrashSpot: CLLocation?
    private let locator = OneShotLocation()

    static let crashWait: TimeInterval = 60

    init() {
        if let data = UserDefaults.standard.data(forKey: "safety.contacts"),
           let saved = try? JSONDecoder().decode([EmergencyContact].self, from: data) {
            contacts = saved
        }
    }

    var urgent: [SafetyEvent] { events.filter(\.isUrgent) }

    // MARK: - Contacts

    func addContact(_ contact: EmergencyContact) {
        guard !contacts.contains(contact) else { return }
        contacts.append(contact)
        saveContacts()
    }

    func removeContact(_ contact: EmergencyContact) {
        contacts.removeAll { $0 == contact }
        saveContacts()
    }

    /// Forget everything (used by "Erase everything on this phone").
    func eraseAll() {
        contacts = []
        events = []
        lastSent = nil
        seen.removeAll()
        saveContacts()
    }

    private func saveContacts() {
        UserDefaults.standard.set(try? JSONEncoder().encode(contacts), forKey: "safety.contacts")
    }

    /// The text for emergency contacts: who, what, roughly where (address),
    /// a map link, when, the phone's battery, and what to do.
    /// "🚨 SOS from Sam: I need help. I'm near 123 Main St, Springfield, IL
    /// (map: …). Sent 1:52 AM · battery 41%. If you can't reach me, call 911."
    func emergencyText(kind: String, at location: CLLocation?) async -> String {
        let first = app?.profile?.name.split(separator: " ").first.map(String.init)
        let what = kind == "crash" ? "I may have been in a car crash." : "I need help."
        var text = "🚨 \(kind == "crash" ? "Possible crash" : "SOS")\(first.map { " from \($0)" } ?? ""): \(what)"
        if let location {
            let place = await Self.addressLine(for: location)
            let c = location.coordinate
            let map = String(format: "https://maps.apple.com/?ll=%.5f,%.5f", c.latitude, c.longitude)
            text += place.map { " I'm near \($0) (map: \(map))." } ?? " My location: \(map)"
        }
        text += " Sent \(Date().formatted(date: .omitted, time: .shortened))"
        if let battery = Self.batteryPercent { text += " · battery \(battery)%" }
        text += ". If you can't reach me, call 911."
        return text
    }

    /// Where you are and how much battery is left, for the family alert:
    /// "Near 123 Main St, Springfield, IL · battery 41%".
    func sosNote(at location: CLLocation?) async -> String {
        var parts: [String] = []
        if let location, let place = await Self.addressLine(for: location) { parts.append("Near \(place)") }
        if let battery = Self.batteryPercent { parts.append("battery \(battery)%") }
        return parts.joined(separator: " · ")
    }

    static var batteryPercent: Int? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        return level < 0 ? nil : Int((level * 100).rounded())
    }

    /// "123 Main St, Springfield, IL".
    static func addressLine(for location: CLLocation) async -> String? {
        guard let place = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let parts = [street.isEmpty ? place.name : street, place.locality, place.administrativeArea].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Sending

    /// Where you are, fast: a recent fix right away, else a fresh one (at most
    /// a few seconds), else the last one the phone knows. SOS never waits long.
    func currentLocation() async -> CLLocation? {
        if let fix = app?.drive.lastFix, Date().timeIntervalSince(fix.timestamp) < 120 { return fix }
        let known = CLLocationManager().location
        if let known, Date().timeIntervalSince(known.timestamp) < 300 { return known }
        let locator = self.locator
        let fresh = await withTaskGroup(of: CLLocation?.self) { group -> CLLocation? in
            group.addTask { await locator.fetch() }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        return fresh ?? known
    }

    /// The demo's own SOS and crash alerts (so trying it shows on the map).
    @ObservationIgnored private var demoSent: [SafetyEvent] = []

    /// Tell the family (through the server) that you need help.
    @discardableResult
    func sendSOS(kind: String = "sos", location: CLLocation? = nil, message: String = "") async -> String? {
        let spot: CLLocation?
        if let location { spot = location } else { spot = await currentLocation() }
        guard let app else { return nil }
        if app.isDemo {
            let me = app.profile
            let event = SafetyEvent(id: Int.random(in: 100_000...999_999), userId: me?.userId ?? 1, name: me?.name ?? "Alex Rivera",
                                    avatarUrl: nil, kind: kind,
                                    latitude: spot?.coordinate.latitude ?? 39.7684, longitude: spot?.coordinate.longitude ?? -86.1581,
                                    message: message, createdAt: Date(), resolvedAt: nil)
            demoSent.insert(event, at: 0)
            lastSent = event
            events = demoSent + Self.demoEvents
            return nil
        }
        if app.usesCloud {
            let first = app.cloud.myName.split(separator: " ").first.map(String.init) ?? "Someone"
            let title = kind == "crash" ? "\(first) may have been in a crash" : "\(first) needs help"
            let problem = await app.cloud.sendAlert(kind: kind, title: title, body: message, category: "safety", location: spot)
            // The server's copy (its log, website and Home Assistant), if there is one.
            if app.serverCopy, let client = app.client {
                let mirrored: SafetyEvent? = try? await client.send(
                    "POST", "/api/safety/sos",
                    body: ["kind": kind, "message": message,
                           "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude]
                )
                serverCopyEventId = mirrored?.id
                if let id = mirrored?.id { Self.rememberMine(id) }
            }
            if let problem { return problem + " Text your emergency contacts or call 911." }
            await refresh()
            lastSent = events.first { $0.userId == app.cloud.myNumber && $0.kind == kind }
            if let id = lastSent?.id { Self.rememberMine(id) }
            return nil
        }
        guard let client = app.client else { return "Text your emergency contacts or call 911." }
        do {
            let event: SafetyEvent = try await client.send(
                "POST", "/api/safety/sos",
                body: [
                    "kind": kind, "message": message,
                    "latitude": spot?.coordinate.latitude, "longitude": spot?.coordinate.longitude,
                ]
            )
            lastSent = event
            Self.rememberMine(event.id)
            await refresh()
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Couldn't send it. Check your internet connection."
        }
    }

    /// End your own SOS or crash alert.
    func imOK(_ event: SafetyEvent? = nil) async {
        guard let target = event ?? lastSent, let app else { return }
        Badges.noteCheckIn()
        if app.isDemo {
            demoSent.removeAll { $0.id == target.id }
            lastSent = nil
            events = demoSent + Self.demoEvents
            return
        }
        if app.usesCloud {
            await app.cloud.resolve(target.id)
            if app.serverCopy, let client = app.client, let id = serverCopyEventId {
                let _: SafetyEvent? = try? await client.send("POST", "/api/safety/events/\(id)/ok", body: [:])
                serverCopyEventId = nil
            }
            let first = app.cloud.myName.split(separator: " ").first.map(String.init) ?? "Someone"
            await app.cloud.sendAlert(kind: "checkin", title: "\(first) is safe", category: "safety")
            lastSent = nil
            await refresh()
            return
        }
        guard let client = app.client else { return }
        let _: SafetyEvent? = try? await client.send("POST", "/api/safety/events/\(target.id)/ok", body: [:])
        lastSent = nil
        await refresh()
    }

    // MARK: - Crash

    /// The phone felt a crash. Ask first; send the alert if nobody answers.
    func possibleCrash(at spot: CLLocation?) {
        guard crashAt == nil else { return }
        crashAt = Date()
        lastCrashSpot = spot
        let content = UNMutableNotificationContent()
        content.title = "Were you in a crash?"
        content.body = "Open GarageTracker and tap I'm OK, or your family is alerted in a minute."
        content.sound = AlertSounds.sound(for: .crash)
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "crash-check", content: content, trigger: nil))
        crashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.crashWait))
            guard let self, !Task.isCancelled, self.crashAt != nil else { return }
            self.crashAt = nil
            let problem = await self.sendSOS(kind: "crash", location: self.lastCrashSpot)
            Notifier.now(
                id: "crash-sent",
                title: problem == nil ? "Your family was alerted" : "Crash alert not sent",
                body: problem ?? "Tap to tell them you're OK."
            )
        }
    }

    /// "I'm OK" before the countdown ends.
    func cancelCrash() {
        crashTask?.cancel()
        crashTask = nil
        crashAt = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["crash-check"])
    }

    /// Ask for help now instead of waiting.
    func crashNeedHelp() async {
        crashTask?.cancel()
        crashTask = nil
        crashAt = nil
        _ = await sendSOS(kind: "crash", location: lastCrashSpot)
    }

    // MARK: - Family alerts

    /// SOS and crash alerts sent from this phone.
    private static let mineKey = "safety.mine"
    private static func rememberMine(_ id: Int) {
        var list = UserDefaults.standard.array(forKey: mineKey) as? [Int] ?? []
        list.append(id)
        UserDefaults.standard.set(Array(list.suffix(50)), forKey: mineKey)
    }

    func refresh() async {
        guard let app else { return }
        if app.isDemo {
            events = demoSent + Self.demoEvents
            return
        }
        let fresh: [SafetyEvent]
        if app.usesCloud {
            fresh = app.cloud.safetyEvents(hours: 24 * 14)
        } else {
            guard let client = app.client,
                  let got: [SafetyEvent] = try? await client.get("/api/safety/events?hours=48") else { return }
            fresh = got
        }
        let myId = app.profile?.userId
        // Who "you" are, so your own SOS never sounds or pops up on your phone
        // (if you need to stay quiet, a siren could give you away). Until
        // that's known, nothing pops up.
        var me = Set<Int>()
        if let myId { me.insert(myId) }
        if app.usesCloud, let number = app.cloud.myNumber { me.insert(number) }
        let sentByMe = Set(UserDefaults.standard.array(forKey: Self.mineKey) as? [Int] ?? [])
        let known = !me.isEmpty
        func isMine(_ event: SafetyEvent) -> Bool { me.contains(event.userId) || sentByMe.contains(event.id) }
        // A local notification for new urgent alerts about someone else.
        for event in fresh where known && event.isUrgent && !isMine(event) && !seen.contains(event.id) && !seen.isEmpty {
            let kind: AlertSounds.Kind = event.kind == "crash" ? .crash : .sos
            Notifier.now(id: "safety-\(event.id)", title: event.title, body: event.message.isEmpty ? "Open GarageTracker to see where." : event.message,
                         sound: AlertSounds.sound(for: kind), timeSensitive: true)
        }
        // Someone else's SOS: full screen, with an alarm, until it's closed.
        if let open = incomingSOS, let now = fresh.first(where: { $0.id == open.id }), !now.isUrgent {
            PhoneRinger.shared.stop()
            incomingSOS = nil
            safeNow = now.name.split(separator: " ").first.map(String.init) ?? now.name
        } else if incomingSOS == nil, known,
                  let alert = fresh.first(where: { $0.isUrgent && !isMine($0) && !closedAlerts.contains($0.id) }) {
            incomingSOS = alert
            // A short alarm to get attention; the screen stays up until closed.
            PhoneRinger.shared.start(seconds: 4, sound: AlertSounds.chosen(alert.kind == "crash" ? .crash : .sos))
        }
        // "Ring phone": a family member is trying to find this phone.
        if let myId {
            let rings = fresh.filter { $0.kind == "ring" && $0.message.hasPrefix("@\(myId) ") && Date().timeIntervalSince($0.createdAt) < 600 }
            if let ring = rings.first(where: { !seen.contains($0.id) }), !seen.isEmpty {
                // Settings › Notifications › "Let family ring this phone".
                if NotifyPrefs.ringAllowed(from: ring.userId) {
                    ringingFrom = ring.name
                    ringingId = ring.id
                    PhoneRinger.shared.start(sound: AlertSounds.chosen(.ring))
                    Notifier.now(id: "ring-\(ring.id)", title: "\(ring.name) is ringing your phone", body: "Tap to stop the sound.",
                                 sound: AlertSounds.sound(for: .ring))
                } else {
                    Notifier.now(id: "ring-\(ring.id)", title: "\(ring.name) tried to ring your phone", body: "You turned off ringing for them in Settings › Notifications.")
                }
            }
        }
        // The person ringing pressed Stop.
        if ringingFrom != nil, let ringingId, fresh.contains(where: { $0.id == ringingId && $0.resolvedAt != nil }) {
            PhoneRinger.shared.stop()
            ringingFrom = nil
            self.ringingId = nil
        }
        seen.formUnion(fresh.map(\.id))
        if seen.isEmpty { seen.insert(-1) }
        events = fresh
    }

    static var demoEvents: [SafetyEvent] {
        let now = Date()
        return [
            SafetyEvent(id: 1, userId: 2, name: "Sam Rivera", avatarUrl: nil, kind: "checkin", latitude: 39.7684, longitude: -86.1581, message: "Home safe", createdAt: now.addingTimeInterval(-1500), resolvedAt: nil),
            SafetyEvent(id: 2, userId: 3, name: "Jordan Rivera", avatarUrl: nil, kind: "low_battery", latitude: nil, longitude: nil, message: "14% left.", createdAt: now.addingTimeInterval(-4000), resolvedAt: nil),
        ]
    }
}

/// One location fix, now.
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    @MainActor
    func fetch() async -> CLLocation? {
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted { return manager.location }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestLocation()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.finish(self?.manager.location)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(returning: location) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fix = locations.last
        DispatchQueue.main.async { self.finish(fix) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.finish(manager.location) }
    }
}
