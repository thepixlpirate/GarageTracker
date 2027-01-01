import CoreLocation
import PhotosUI
import SwiftData
import SwiftUI

/// Settings, laid out like other family-locator apps: the group you're in at
/// the top, then settings for that group, then settings for everything.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The group you're looking at on the map, if any.
    var group: CircleInfo? = nil
    var changed: () async -> Void = {}
    @State private var groups: [CircleInfo] = []
    @State private var picked: CircleInfo?
    @State private var members: [FamilyMember] = []
    @State private var addingPerson = false
    @State private var confirmSignOut = false

    static let privacyURL = URL(string: "https://github.com/thepixlpirate/GarageTracker/blob/main/docs/app-store/privacy-policy.md")!
    static let sourceURL = URL(string: "https://github.com/thepixlpirate/GarageTracker")!

    private var current: CircleInfo? { picked ?? group ?? groups.first }

    var body: some View {
        NavigationStack {
            List {
                groupHeader

                Section {
                    row("person.crop.circle.fill", "Your profile", "Your name, photo and how you look on the map", tint: Color.brand) { AccountSettingsView() }
                    row("location.fill", "Location sharing", "Sharing on or off, pause, battery saver, guest links", tint: .cyan) { LocationSharingView() }
                    row("bell.badge.fill", "Notifications", "What you're told about: arrivals, drives, battery", tint: .orange) { MyNotificationsView(group: current) }
                } header: {
                    sectionTitle("You", "person.fill")
                }

                Section {
                    if let current {
                        row("person.3.fill", "Members", "Who's in \(current.name), invite or remove people", tint: .blue) {
                            GroupManageView(group: current) { await reload() }
                        }
                    }
                    row("mappin.and.ellipse", "Places and alerts", "Home, work, school, arrival and curfew alerts", tint: .indigo) { FamilyScreen() }
                } header: {
                    sectionTitle(current.map { "Your group: \($0.name)" } ?? "Your group", "person.3.fill")
                }

                Section {
                    row("sos", "SOS and crash detection", "Emergency alerts, who gets them, emergency contacts", tint: .red) { SafetySettingsView() }
                    row("lock.shield.fill", "Privacy and security", "Our promise, drive history, delete everything", tint: .teal) { PrivacySecurityView() }
                } header: {
                    sectionTitle("Safety and privacy", "shield.fill")
                }

                Section {
                    row("car.fill", "Driving and vehicles", "Your usual vehicle, garage features, miles or km", tint: Color.navy) { DrivingSettingsView() }
                    row("map.fill", "Map and appearance", "Light or dark, map style, place suggestions", tint: .green) { MapAppearanceView() }
                } header: {
                    sectionTitle("App", "iphone")
                }

                Section {
                    row("questionmark.circle.fill", "How to use GarageTracker", "Step-by-step guides to the main features", tint: Color.brand) { HowToGuide() }
                    row("server.rack", "Your own server", "Optional: use your own server and website", tint: .gray) { OwnServerView() }
                    row("info.circle.fill", "About", "Version, help, report a problem, credits", tint: .gray) { AboutSettingsView() }
                } header: {
                    sectionTitle("More", "ellipsis.circle.fill")
                }

                Section {
                    VStack(spacing: 12) {
                        Text("Version \(Self.version) • Private family sharing • Free & open")
                            .font(.rounded(11)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(app.isDemo ? "Leave the demo" : "Sign out") { confirmSignOut = true }
                            .font(.rounded(12, .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 15).frame(height: 30)
                            .background(Color.chip, in: Capsule())
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .settingsLook()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $addingPerson) { AddPersonFlow() }
            .task { await reload() }
            .confirmationDialog(
                app.isDemo ? "Leave the demo?" : "Sign out?",
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button(app.isDemo ? "Leave the demo" : "Sign out", role: .destructive) {
                    dismiss()
                    Task { await app.signOut() }
                }
            } message: {
                Text(app.isDemo ? "You can set up your own family next." : "This phone stops sharing its location with your groups. Your garage on this phone stays.")
            }
        }
    }

    /// The group at the top: who's in it, an invite button, and a switcher.
    @ViewBuilder private var groupHeader: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AvatarStack(drivers: shownMembers.map(\.asDriver), size: 38, most: 2)
                        .fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        if groups.count > 1 {
                            Menu {
                                ForEach(groups) { g in Button(g.name) { picked = g } }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(current?.name ?? "Your family").font(.rounded(18, .semibold))
                                    Image(systemName: "chevron.down").font(.rounded(9, .bold))
                                }
                                .foregroundStyle(.primary)
                            }
                        } else {
                            Text(current?.name ?? "Your family").font(.rounded(18, .semibold))
                        }
                        Text("\(shownMembers.count) \(shownMembers.count == 1 ? "member" : "members")")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button { addingPerson = true } label: {
                        Label("Invite", systemImage: "plus")
                            .font(.rounded(15, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(Color.brand, in: Capsule())
                            .fixedSize()
                    }
                    .buttonStyle(.plain)
                }
                Toggle(isOn: Binding(
                    get: { sharingOn },
                    set: { on in
                        if !app.isDemo { app.tracking.setEnabled(on) }
                        Task { try? await app.setSharing(on) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sharingOn ? "Sharing my location" : "Location sharing is paused")
                            .font(.rounded(15, .medium))
                            .foregroundStyle(sharingOn ? Color.primary : Color.red)
                        Text(sharingOn ? "Your group can see where you are" : "Your group sees where you were last")
                            .font(.rounded(12)).foregroundStyle(.secondary)
                    }
                }
                .tint(Color.brand)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background((sharingOn ? Color.brand : Color.red).opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.vertical, 8)
            .listRowBackground(
                LinearGradient(colors: [Color.brand.opacity(0.1), Color.card], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
        }
    }

    private func sectionTitle(_ text: String, _ symbol: String) -> some View {
        Label {
            Text(text).font(.rounded(17, .bold)).foregroundStyle(.primary).lineLimit(1)
        } icon: {
            Image(systemName: symbol).font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
        }
        .labelStyle(.titleAndIcon)
        .textCase(nil)
        .padding(.leading, -4)
    }

    /// The same switch as in Location sharing.
    private var sharingOn: Bool {
        app.isDemo ? (app.profile?.shareLocation ?? true) : (app.tracking.isEnabled && (app.profile?.shareLocation ?? true))
    }

    private var shownMembers: [FamilyMember] {
        guard let current else { return members }
        let ids = Set(current.members.map(\.userId))
        return members.filter { ids.contains($0.userId) }
    }

    private func row<Destination: View>(_ symbol: String, _ title: String, _ subtitle: String, tint: Color = Color.brand,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            SettingsRow(symbol: symbol, title: title, subtitle: subtitle, tint: tint, chevron: false)
        }
    }

    private func reload() async {
        groups = await app.circles()
        if let p = picked { picked = groups.first { $0.id == p.id } }
        members = (try? await app.members()) ?? []
        await changed()
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// One settings row: an icon on a soft tile, a title and a short description.
struct SettingsRow: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Color.brand
    var chevron = true

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.rounded(16, .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16)).foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle).font(.rounded(13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Account

struct AccountSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var saving = false
    @State private var saved = false
    @State private var error: String?
    @FocusState private var editing: Bool

    private var changed: Bool {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return !clean.isEmpty && clean != app.profile?.name
    }

    var body: some View {
        Form {
            MyLookSection()
        }
        .settingsLook()
        .navigationTitle("Account & profile")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = app.profile?.name ?? "" }
    }

    private func save() async {
        guard changed else { editing = false; return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await app.setName(name)
            editing = false
            withAnimation { saved = true }
            try? await Task.sleep(for: .seconds(2))
            withAnimation { saved = false }
        } catch {
            self.error = errorText(error)
        }
    }
}

// MARK: - Location sharing

struct LocationSharingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var error: String?

    var body: some View {
        let tracking = app.tracking
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { app.isDemo ? (app.profile?.shareLocation ?? true) : (tracking.isEnabled && (app.profile?.shareLocation ?? true)) },
                    set: { on in
                        if !app.isDemo { tracking.setEnabled(on) }
                        Task { do { try await app.setSharing(on) } catch { self.error = errorText(error) } }
                    }
                )) {
                    Label("Share my location", systemImage: "location.fill")
                }
                .tint(Color.brand)
                if tracking.isEnabled {
                    Toggle(isOn: Binding(get: { tracking.batterySaver }, set: { tracking.setBatterySaver($0) })) {
                        Label("Battery saver", systemImage: "battery.75percent")
                    }
                    .tint(Color.brand)
                    Toggle(isOn: Binding(
                        get: { BatterySaver.isOn },
                        set: { UserDefaults.standard.set($0, forKey: BatterySaver.key) }
                    )) {
                        Label("Share my spot before my phone dies", systemImage: "battery.0percent")
                    }
                    .tint(Color.brand)
                    if let sent = tracking.lastSent {
                        LabeledContent("Last updated", value: Format.ago(sent))
                    }
                    if tracking.authorization == .denied || tracking.authorization == .restricted
                        || tracking.authorization == .authorizedWhenInUse {
                        Button("Allow \"Always\" in iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
            } footer: {
                Text("The people in your groups see where you are. Nobody else does: no company, no ads, no data brokers. Battery saver updates about every 500 m and uses very little battery. At 10% battery, your family gets an alert with your last spot, so they know where you were if your phone dies.")
            }

            Section {
                NavigationLink {
                    PrivacyScreen()
                } label: {
                    Label("Pause, show area only, guest links", systemImage: "hand.raised.fill")
                }
            } footer: {
                Text("Take a break from sharing, show only your town, or send a guest a link that stops working on its own.")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .settingsLook()
        .navigationTitle("Location sharing")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Driving and vehicles

struct DrivingSettingsView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(AppMode.garageKey) private var garageOn = true
    @AppStorage("drive.speedingKmh") private var speedingKmh = 128.75
    private var speedingChoices: [Double] {
        let values: [Double] = Units.miles ? [55, 60, 65, 70, 75, 80, 85, 90].map { $0 * Units.kmPerMile } : [90, 100, 110, 120, 130, 140]
        // Use the saved value itself for its row, so the picker shows it picked.
        let snapped = values.map { abs($0 - speedingKmh) < 0.5 ? speedingKmh : $0 }
        return snapped.contains(speedingKmh) ? snapped : (snapped + [speedingKmh]).sorted()
    }
    @AppStorage(Units.distanceKey) private var distanceUnit = "auto"
    @AppStorage(Units.volumeKey) private var volumeUnit = "auto"
    @AppStorage(Units.temperatureKey) private var temperatureUnit = "auto"
    @AppStorage(LiveDrives.enabledKey) private var liveDrives = true
    @AppStorage(TireChecks.monthlyKey) private var tireMonthly = true
    @AppStorage(TireChecks.coldKey) private var tireCold = true
    @State private var members: [FamilyMember] = []
    @State private var hiddenLive: Set<Int> = LiveDrives.hidden
    @Query(sort: \Car.name) private var garageCars: [Car]
    @AppStorage(PhoneMiles.carKey) private var milesCar: String?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Show family drives live", isOn: $liveDrives)
                    .onChange(of: liveDrives) { _, on in if !on { Task { await LiveDrives.endAll() } } }
                if liveDrives {
                    ForEach(members.filter { !$0.isYou }) { member in
                        Toggle(isOn: Binding(
                            get: { !hiddenLive.contains(member.userId) },
                            set: { on in
                                LiveDrives.set(member.userId, shown: on)
                                hiddenLive = LiveDrives.hidden
                            }
                        )) {
                            HStack(spacing: 10) {
                                PersonAvatar(driver: member.asDriver, size: 28)
                                Text(member.name)
                            }
                        }
                    }
                }
            } header: {
                Text("Live drive status")
            } footer: {
                Text("While someone you pick is driving, their speed, street and drive time show on your Lock Screen and in the Dynamic Island. It goes away when they stop.")
            }
            Section {
                Picker("Use it for", selection: $garageOn) {
                    Text("Family and vehicles").tag(true)
                    Text("Family only").tag(false)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("What you use GarageTracker for")
            } footer: {
                Text(garageOn
                    ? "The family map and safety, plus your garage, fill-ups, service and drives. This only changes your phone, not anyone else's."
                    : "Just the family map, driving and safety. The Garage tab and vehicles on the map are hidden. Nothing is deleted, and this only changes your phone.")
            }
            if GarageBackup.available != nil {
                Section { GarageBackupRow() } footer: {
                    Text("Kept for 30 days after your server's garage replaced this phone's.")
                }
            }
            if garageOn && !garageCars.isEmpty {
                Section {
                    Picker("Add my drive miles to", selection: Binding(
                        get: { PhoneMiles.car(in: garageCars)?.id.uuidString ?? "" },
                        set: { milesCar = $0 }
                    )) {
                        Text("Off").tag("")
                        ForEach(garageCars) { car in Text(car.title).tag(car.id.uuidString) }
                    }
                } header: {
                    Text("Mileage")
                } footer: {
                    Text("For a vehicle without the OBD2 plug-in: miles you drive are added to its odometer, so service reminders stay right. Riding along with someone else counts too, so turn it off for those trips or fix the odometer after.")
                }
            }
            if !app.vehicles.isEmpty {
                Section {
                    Picker("This phone also moves", selection: Binding(
                        get: { app.trackerVin ?? "" },
                        set: { vin in Task { do { try await app.setTrackerVehicle(vin.isEmpty ? nil : vin) } catch { self.error = errorText(error) } } }
                    )) {
                        Text("No vehicle").tag("")
                        ForEach(app.vehicles) { vehicle in
                            Text(vehicle.title).tag(vehicle.vin)
                        }
                    }
                } footer: {
                    Text("Drives you take are added to the vehicle you usually drive, along with the miles.")
                }
            }
            Section {
                NavigationLink {
                    SafetySettingsView()
                } label: {
                    Label("Crash detection", systemImage: "car.side.rear.and.collision.and.car.side.front")
                }
            }
            Section {
                ForEach(FeatureFlag.allCases.filter { garageOn || ![.mileageLog, .driveCost, .recalls].contains($0) }) { flag in
                    FeatureToggle(flag: flag)
                }
            } header: {
                Text("Features")
            } footer: {
                Text("Turn off anything you don't use.")
            }
            if garageOn {
                Section {
                    Toggle("Monthly check", isOn: $tireMonthly)
                        .onChange(of: tireMonthly) { _, _ in TireChecks.schedule() }
                    Toggle("When it turns cold", isOn: $tireCold)
                } header: {
                    Text("Tire pressure reminders")
                } footer: {
                    Text("A reminder on the 1st of each month, and a heads-up when it's going to be at least 15°F colder than today, since tires lose about 1 PSI for every 10°F.")
                }
            }
            Section {
                Picker("Speeding alert", selection: $speedingKmh) {
                    ForEach(speedingChoices, id: \.self) { kmh in
                        Text(Format.speed(kmh: kmh)).tag(kmh)
                    }
                }
            } header: {
                Text("Speeding")
            } footer: {
                Text("Driving over the posted speed limit always counts. Going faster than this anywhere counts as speeding too, and shows in Driving Insights and alerts.")
            }
            Section {
                Picker("Distance & speed", selection: $distanceUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem != .metric ? "miles" : "km"))").tag("auto")
                    Text("Miles, mph").tag("mi")
                    Text("Kilometers, km/h").tag("km")
                }
                Picker("Fuel", selection: $volumeUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem == .us ? "gallons" : "liters"))").tag("auto")
                    Text("Gallons").tag("gal")
                    Text("Liters").tag("L")
                }
                Picker("Temperature", selection: $temperatureUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem != .metric ? "°F" : "°C"))").tag("auto")
                    Text("Fahrenheit (°F)").tag("F")
                    Text("Celsius (°C)").tag("C")
                }
            } header: {
                Text("Units")
            } footer: {
                Text("Fuel economy shows as \(Units.miles && Units.gallons ? "MPG" : Units.miles ? "MPG (UK)" : "L/100 km"). Automatic follows your iPhone's region.")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .settingsLook()
        .task { members = (try? await app.members()) ?? [] }
        .navigationTitle("Driving and vehicles")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Map and appearance

struct MapAppearanceView: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage(MapDayNight.modeKey) private var mapMode = "sun"
    @AppStorage(MapDayNight.lightFromKey) private var lightFrom = 7 * 60
    @AppStorage(MapDayNight.darkFromKey) private var darkFrom = 19 * 60
    @AppStorage("map.placeSuggestions") private var placeSuggestions = true

    var body: some View {
        Form {
            Section {
                Picker("Map", selection: $mapMode) {
                    ForEach(MapDayNight.options) { Text($0.title).tag($0.id) }
                }
                if mapMode == "times" {
                    DatePicker("Light from", selection: minutes($lightFrom), displayedComponents: .hourAndMinute)
                    DatePicker("Dark from", selection: minutes($darkFrom), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Light and dark map")
            } footer: {
                Text(mapMode == "sun"
                    ? "The map is light during the day and dark after sunset where you are."
                    : "Choose when the map turns light and dark.")
            }
            Section {
                Picker("App", selection: $appearance) {
                    Text("Match Phone").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("App")
            }
            Section {
                Toggle("Place suggestions", isOn: $placeSuggestions).tint(Color.brand)
            } footer: {
                Text("Stars on spots your family visits often, so you can save them as places.")
            }
        }
        .settingsLook()
        .navigationTitle("Map and appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func minutes(_ value: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(value.wrappedValue * 60)) },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                value.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

// MARK: - Privacy and security

struct PrivacySecurityView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(TripHistory.key) private var keepDays = 0
    @State private var confirmErase = false
    @State private var erasing = false

    var body: some View {
        Form {
            Section {
                NavigationLink { PrivacyPromiseView() } label: { Label("Our privacy promise", systemImage: "lock.shield.fill") }
                NavigationLink { WhoLookedView() } label: { Label("Who looked at my location", systemImage: "eye.fill") }
                Link(destination: SettingsScreen.privacyURL) { Label("Privacy policy", systemImage: "doc.text.fill") }
            }
            Section {
                Picker(selection: $keepDays) {
                    ForEach(TripHistory.choices, id: \.days) { Text($0.label).tag($0.days) }
                } label: {
                    Label("Keep my drives", systemImage: "clock.arrow.circlepath")
                }
            } header: {
                Text("Drive history")
            } footer: {
                Text(keepDays == 0
                     ? "Drives and their routes stay on this phone until you delete them."
                     : "Drives older than \(TripHistory.label(keepDays)) are deleted from this phone on their own. Drives marked Business for your mileage log are kept.")
            }
            Section {
                Button(role: .destructive) { confirmErase = true } label: {
                    HStack {
                        Text("Delete everything")
                        if erasing { Spacer(); ProgressView() }
                    }
                }
                .disabled(erasing)
            } footer: {
                Text("Deletes all your GarageTracker data from this phone and from iCloud, and takes you out of every group.")
            }
        }
        .settingsLook()
        .navigationTitle("Privacy and security")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: keepDays) { _, _ in TripHistory.prune(app.localStore.mainContext) }
        .confirmationDialog("Delete everything?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                erasing = true
                Task { await app.eraseEverything(); erasing = false }
            }
        } message: {
            Text("Your vehicles, records, drives, emergency contacts, map icon and settings are deleted from this phone. In iCloud, groups you made are deleted for everyone in them, and you're removed from groups you joined. This can't be undone.")
        }
    }
}

// MARK: - Your own server (optional)

struct OwnServerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var confirmForget = false
    @State private var forgetting = false

    static let installURL = URL(string: "https://github.com/thepixlpirate/GarageTracker#optional-run-your-own-server")!

    private struct Benefit: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private let benefits: [Benefit] = [
        Benefit(symbol: "clock.arrow.circlepath", title: "Your full history, forever",
                detail: "Your phone keeps your drives for as long as you choose. A server also keeps the whole family's drives, garage records and SOS logs in one place, so you can look back months or years."),
        Benefit(symbol: "desktopcomputer", title: "A website for the whole family",
                detail: "See the family map, the garage and recent activity in any web browser, on a computer or tablet."),
        Benefit(symbol: "externaldrive.fill.badge.checkmark", title: "Your own backup",
                detail: "A copy of your vehicles, service records, fill-ups and places lives on your own hardware, not just on your phone or in iCloud."),
        Benefit(symbol: "house.fill", title: "Home Assistant and Homebridge",
                detail: "Arrivals, departures and SOS alerts can turn on lights or announce who's home, through Home Assistant or Homebridge and the Apple Home app."),
        Benefit(symbol: "exclamationmark.triangle.fill", title: "SOS on the web",
                detail: "When someone sends an SOS, it shows on the website as well as on everyone's phones."),
        Benefit(symbol: "lock.shield.fill", title: "Private by design",
                detail: "It runs on your computer, NAS or home server. Nothing goes to us, there's no account with us, and it's free and open source."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .font(.rounded(30, .semibold)).foregroundStyle(Color.brand)
                        .frame(width: 70, height: 70)
                        .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(app.isConnected ? "Your server is connected" : "Run your own GarageTracker server")
                        .font(.rounded(24, .bold)).multilineTextAlignment(.center)
                    Text("Optional. The app works fully without one: your family shares through iCloud. A server adds more on top.")
                        .font(.rounded(15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                if let host = app.serverURL?.host, app.isConnected {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Connected to").font(.rounded(12)).foregroundStyle(.secondary)
                            Text(host).font(.rounded(16, .semibold))
                        }
                        Spacer()
                        if let url = app.serverURL {
                            Button("Open website") { openURL(url) }.font(.rounded(14, .semibold))
                        }
                    }
                    .formCard()
                    ServerModeCard()
                    Button { confirmForget = true } label: {
                        Label(forgetting ? "Disconnecting…" : "Disconnect this server", systemImage: "xmark.circle")
                            .font(.rounded(16, .semibold)).foregroundStyle(.red)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(forgetting)
                    .confirmationDialog("Disconnect from \(host)?", isPresented: $confirmForget, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) {
                            Task {
                                forgetting = true
                                await app.forgetServer()
                                forgetting = false
                            }
                        }
                    } message: {
                        Text("This phone stops using your server and goes back to sharing with your family through iCloud. You stay signed in to the app, and your server keeps its own copy of everything.")
                    }
                } else {
                    VStack(spacing: 10) {
                        NavigationLink { ConnectView() } label: {
                            HStack {
                                Text("Connect my server").font(.rounded(17, .semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 52)
                            .background(Color.navy, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Text("Type its address or scan the QR code on its website.").font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    .formCard()
                }

                VStack(alignment: .leading, spacing: 14) {
                    Label("WHAT A SERVER ADDS", systemImage: "bolt.fill")
                        .font(.rounded(13, .medium)).foregroundStyle(.secondary)
                    ForEach(benefits) { b in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: b.symbol)
                                .font(.rounded(17)).foregroundStyle(Color.brand)
                                .frame(width: 34, height: 34)
                                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title).font(.rounded(16, .semibold))
                                Text(b.detail).font(.rounded(13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .formCard()

                VStack(alignment: .leading, spacing: 10) {
                    Label("GET THE SERVER", systemImage: "arrow.down.circle.fill")
                        .font(.rounded(13, .medium)).foregroundStyle(.secondary)
                    Text("It runs on almost anything that's always on: a home server, a NAS, a Raspberry Pi or a spare computer. Setup takes about 10 minutes.")
                        .font(.rounded(14))
                    linkRow("Download GarageTracker Server", "Step-by-step install guide", "shippingbox.fill", Self.installURL)
                    linkRow("Source code", "Free and open source on GitHub", "chevron.left.forwardslash.chevron.right", SettingsScreen.sourceURL)
                }
                .formCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationTitle("Your own server")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func linkRow(_ title: String, _ detail: String, _ symbol: String, _ url: URL) -> some View {
        Button { openURL(url) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Color.brand).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(15, .semibold)).foregroundStyle(.primary)
                    Text(detail).font(.rounded(12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color.brand.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - About

struct AboutSettingsView: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: SettingsScreen.version)
                Link(destination: SettingsScreen.sourceURL) {
                    Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                NavigationLink { CreditsView() } label: { Label("Open-source credits", systemImage: "heart.fill") }
            }
            Section("Help") {
                Link(destination: URL(string: "https://github.com/thepixlpirate/GarageTracker/issues/new?template=bug_report.yml")!) {
                    Label("Report a problem", systemImage: "ladybug.fill")
                }
                Link(destination: URL(string: "https://github.com/thepixlpirate/GarageTracker/issues/new?template=feature_request.yml")!) {
                    Label("Suggest a feature", systemImage: "lightbulb.fill")
                }
                Link(destination: SettingsScreen.privacyURL) {
                    Label("Privacy policy", systemImage: "hand.raised.fill")
                }
            }
        }
        .settingsLook()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CreditsView: View {
    var body: some View {
        List {
            Section {
                Text("GarageTracker's server is built on MyGarage by homelabforge (MIT License). Thank you!")
            }
            Section("Vehicle lookups") {
                Text("VIN details come from the U.S. National Highway Traffic Safety Administration's free vPIC service.")
            }
            Section("Maps") {
                Text("Maps in this app are Apple Maps. The website uses OpenFreeMap and OpenStreetMap data (© OpenStreetMap contributors).")
            }
        }
        .navigationTitle("Credits")
    }
}

/// The plain-English promise shown in Settings > About.
struct PrivacyPromiseView: View {
    private let promises: [(String, String)] = [
        ("nosign", "No ads, ever."),
        ("eye.slash", "No tracking, analytics or data collection of any kind."),
        ("hand.raised", "Your locations, drives and records are never sold, shared or looked at. Only you and the people you share with can see them."),
        ("person.crop.circle.badge.xmark", "No account with us and no subscription. Every feature is free."),
        ("chevron.left.forwardslash.chevron.right", "Open source, so anyone can check that these promises are kept."),
    ]

    var body: some View {
        List {
            Section {
                ForEach(promises, id: \.1) { symbol, text in
                    Label {
                        Text(text)
                    } icon: {
                        Image(systemName: symbol).foregroundStyle(.tint)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("GarageTracker is a safe alternative to family-locator apps that make money from your location.")
                    .textCase(nil)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
        .navigationTitle("Privacy promise")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FeatureToggle: View {
    let flag: FeatureFlag
    @AppStorage private var on: Bool

    init(flag: FeatureFlag) {
        self.flag = flag
        _on = AppStorage(wrappedValue: true, flag.key)
    }

    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(flag.title)
                Text(flag.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}


/// Who runs the family with a server connected: iCloud (the server keeps a
/// copy, the usual way) or the server itself (how older setups worked).
struct ServerModeCard: View {
    @Environment(AppModel.self) private var app
    @State private var confirm = false
    @State private var working = false
    @State private var inviting = false
    @State private var inviteNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: app.serverCopy && app.cloudUsable ? "icloud.fill" : "server.rack")
                    .font(.rounded(18, .semibold)).foregroundStyle(Color.brand)
                    .frame(width: 36, height: 36)
                    .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.serverCopy && app.cloudUsable ? "iCloud runs your family" : "Your server runs your family")
                        .font(.rounded(16, .bold))
                    Text(app.serverCopy && !app.cloudUsable
                         ? "iCloud isn't available on this phone right now, so your server runs the map, places and alerts until it is."
                         : app.serverCopy
                         ? "The map, places and alerts go through iCloud. Your server keeps a copy of this phone's location, drives, places and garage for the website and history."
                         : "The map, places and alerts go through your server. Everyone has to be signed in to it to show up.")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    Task { await app.syncGarageNow() }
                } label: {
                    Label(app.syncingGarage ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath")
                        .font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .disabled(app.syncingGarage)
                Spacer()
                if let last = app.lastGarageSync {
                    Text("Synced \(last.formatted(.relative(presentation: .named)))")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            if app.serverCopy && !app.cloud.otherMembers().isEmpty {
                Button {
                    Task {
                        inviting = true
                        do {
                            let sent = try await app.inviteGroupToServer()
                            inviteNote = sent == 0
                                ? "Everyone has an invite already. New people in your group get one automatically."
                                : "Sent to \(sent) \(sent == 1 ? "person" : "people"). They'll see a note in the app to tap. Anyone who doesn't still shows up in the app as usual."
                        } catch {
                            inviteNote = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        }
                        inviting = false
                    }
                } label: {
                    Label(inviting ? "Sending…" : (app.invitedGroupToServer ? "Send invites again" : "Ask my iCloud group to save a copy here too"),
                          systemImage: "person.2.badge.plus")
                        .font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
                }
                .disabled(inviting)
                if let inviteNote {
                    Text(inviteNote).font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            if let problem = app.serverCopyProblem, app.serverCopy {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.rounded(12)).foregroundStyle(.secondary)
            }
            Button { confirm = true } label: {
                Text(app.serverCopy ? "Let my server run the family instead" : "Use iCloud, with my server keeping a copy")
                    .font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
            }
            .disabled(working)
            .confirmationDialog(app.serverCopy ? "Let your server run the family?" : "Use iCloud for the family?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button(app.serverCopy ? "Use my server" : "Use iCloud") {
                    Task {
                        working = true
                        await app.setServerCopy(!app.serverCopy)
                        working = false
                    }
                }
            } message: {
                Text(app.serverCopy
                     ? "Only people signed in to your server will show on your map. People only in your iCloud group won't."
                     : "Your map will show your iCloud group. Your server keeps getting a copy from this phone. People only on your server need to join your iCloud group to show up.")
            }
        }
        .formCard()
    }
}
