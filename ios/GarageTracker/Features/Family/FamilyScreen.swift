import CoreImage.CIFilterBuiltins
import MapKit
import SwiftUI

/// Everything about the family in one place: who's in it, inviting people,
/// places with arrive and leave alerts, circles, and family alert settings.
struct FamilyScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var members: [FamilyMember] = []
    @State private var circles: [CircleInfo] = []
    @State private var alerts: FamilyAlertSettings?
    @State private var rules: [ArrivalRule] = []
    @State private var newRule: ArrivalRule?
    @State private var error: String?
    @State private var showInvite = false
    @State private var invite: Invite?
    @State private var newPlace: Place?
    @State private var newCircle = false
    @State private var newCircleName = ""
    @State private var removing: FamilyMember?

    private var hasFamily: Bool { app.hasFamily }

    var body: some View {
        NavigationStack {
            Form {
                if hasFamily {
                    peopleSection
                    placesSection
                    rulesSection
                    circlesSection
                    if app.isFamilyAdmin, alerts != nil {
                        alertsSection
                        privacySwitchesSection
                    }
                } else {
                    noServerSection
                }
            }
            .navigationTitle("Family")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            .confirmationDialog(removing.map { "Remove \($0.name)?" } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { member in
                Button("Remove \(member.name)", role: .destructive) {
                    Task {
                        do {
                            try await app.removeFromFamily(member)
                            await load()
                        } catch { self.error = errorText(error) }
                    }
                }
            } message: { member in
                Text("\(member.name) leaves every group and stops seeing everyone. Their own phone and garage aren't touched.")
            }
            .sheet(isPresented: $showInvite) {
                InviteNewView { made in
                    showInvite = false
                    invite = made
                    Task { await load() }
                }
            }
            .sheet(item: $invite) { made in
                InviteCodeView(invite: made)
            }
            .sheet(item: $newPlace) { place in
                PlaceEditView(place: place, isNew: true)
            }
            .sheet(item: $newRule, onDismiss: { Task { await load() } }) { rule in
                NavigationStack {
                    ArrivalRuleEditView(rule: rule, isNew: true, members: members)
                }
            }
            .alert("New group", isPresented: $newCircle) {
                TextField("Name", text: $newCircleName)
                Button("Cancel", role: .cancel) { newCircleName = "" }
                Button("Make it") {
                    let name = newCircleName.trimmingCharacters(in: .whitespaces)
                    newCircleName = ""
                    guard !name.isEmpty else { return }
                    Task {
                        do {
                            _ = try await app.saveCircle(id: nil, name: name)
                            await load()
                        } catch { self.error = errorText(error) }
                    }
                }
            } message: {
                Text("Like Family, Friends or Kids. People only see the others in their groups.")
            }
        }
    }

    // MARK: - Sections

    private var noServerSection: some View {
        Section {
            NavigationLink {
                ConnectView()
            } label: {
                Label("Use your own server", systemImage: "server.rack")
            }
        } header: {
            Text("Share with your family")
        } footer: {
            Text("Optional. Your family already shares through iCloud.")
        }
    }

    private var peopleSection: some View {
        Section {
            ForEach(members) { member in
                MemberRow(member: member, canInvite: app.isFamilyAdmin, newCode: {
                    Task {
                        do { invite = try await app.invite(userId: member.userId) } catch { self.error = errorText(error) }
                    }
                }, remove: { removing = member })
            }
            if app.isFamilyAdmin {
                Button {
                    showInvite = true
                } label: {
                    Label("Invite someone", systemImage: "person.badge.plus")
                }
            }
        } header: {
            Text("People")
        } footer: {
            Text(app.isFamilyAdmin
                ? "They install GarageTracker, then scan the invite's QR code or open its link. No password needed."
                : "Ask whoever made your group to invite someone.")
        }
    }

    private var placesSection: some View {
        Section {
            ForEach(app.places) { place in
                NavigationLink {
                    PlaceEditView(place: place, isNew: false)
                } label: {
                    HStack {
                        Image(systemName: placeSymbol(place.name))
                            .foregroundStyle(.tint)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                            Text(place.notify ? (place.scheduleText.map { "Alerts: \($0)" } ?? "Arrive and leave alerts") : "No alerts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button {
                newPlace = Place(id: 0, name: "", latitude: 0, longitude: 0, radiusM: 150, notify: true)
            } label: {
                Label("Add a place", systemImage: "mappin.and.ellipse")
            }
        } header: {
            Text("Places")
        } footer: {
            Text("Home, Work, School... You get an alert when someone arrives or leaves, and the map says \"Sam at Home\".")
        }
    }

    private var rulesSection: some View {
        Section {
            ForEach(rules) { rule in
                NavigationLink {
                    ArrivalRuleEditView(rule: rule, isNew: false, members: members)
                        .onDisappear { Task { await load() } }
                } label: {
                    HStack {
                        Image(systemName: rule.isCurfew ? "moon.fill" : "clock.fill")
                            .foregroundStyle(rule.enabled ? Color.accentColor : .secondary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.isCurfew
                                ? "\(rule.personName) at \(rule.placeName) by \(Weekdays.clock(rule.minute))"
                                : "\(rule.personName) at \(rule.placeName) by \(Weekdays.clock(rule.minute))")
                            Text((rule.isCurfew ? "Curfew · " : "Arrival · ") + Weekdays.describe(rule.days) + (rule.enabled ? "" : " · Off"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button {
                guard let place = app.places.first, let person = members.first(where: { !$0.isYou }) ?? members.first else { return }
                newRule = ArrivalRule(id: 0, userId: person.userId, placeId: place.id, kind: "arrive_by", days: "1111100", minute: 8 * 60, enabled: true, personName: person.name, placeName: place.name)
            } label: {
                Label("Add an arrival or curfew alert", systemImage: "alarm")
            }
            .disabled(app.places.isEmpty || members.isEmpty)
        } header: {
            Text("Arrival and curfew alerts")
        } footer: {
            Text(app.places.isEmpty
                ? "Add a place first, like School or Home."
                : "\"Jordan isn't at School by 8:00\" or \"Jordan isn't Home by 10 PM\". You only hear about it when something's off.")
        }
    }

    @ViewBuilder private var privacySwitchesSection: some View {
        if let current = alerts {
            Section {
                Toggle("People can pause sharing", isOn: switchBinding(current, \.allowPause))
                Toggle("People can share their area only", isOn: switchBinding(current, \.allowArea))
                Toggle("Show people who looked at them", isOn: switchBinding(current, \.viewLog))
                Toggle("Guest links", isOn: switchBinding(current, \.guestLinks))
            } header: {
                Text("Family privacy options")
            } footer: {
                Text("Turn off anything your family shouldn't use. These apply to everyone in the family.")
            }
        }
    }

    private func switchBinding(_ current: FamilyAlertSettings, _ key: WritableKeyPath<FamilyAlertSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { current[keyPath: key] },
            set: { value in
                var next = current
                next[keyPath: key] = value
                saveAlerts(next)
            }
        )
    }

    private var circlesSection: some View {
        Section {
            ForEach(circles) { circle in
                NavigationLink {
                    GroupManageView(group: circle) { await load() }
                } label: {
                    LabeledContent(circle.name, value: circle.members.count == 1 ? "1 person" : "\(circle.members.count) people")
                }
            }
            Button {
                newCircle = true
            } label: {
                Text("New group")
            }
        } header: {
            Text("Groups")
        } footer: {
            Text("Optional. Groups like Family and Friends. Once there's a group, people only see the others in their groups. Switch between them at the top of the map.")
        }
    }

    @ViewBuilder private var alertsSection: some View {
        if let current = alerts {
            Section {
                Picker("Speed alert", selection: Binding(
                    get: { Int((Units.displaySpeed(kmh: current.speedAlertKmh) / 5).rounded() * 5) },
                    set: { value in
                        var next = current
                        next.speedAlertKmh = value == 0 ? 0 : Units.miles ? Double(value) * Units.kmPerMile : Double(value)
                        saveAlerts(next)
                    }
                )) {
                    Text("Off").tag(0)
                    ForEach(Array(stride(from: Units.miles ? 60 : 100, through: Units.miles ? 100 : 160, by: 5)), id: \.self) { value in
                        Text("Over \(value) \(Units.speedUnit)").tag(value)
                    }
                }
                Toggle("SOS, crash and check-in alerts", isOn: Binding(
                    get: { current.notifySafetyAlerts },
                    set: { var next = current; next.notifySafetyAlerts = $0; saveAlerts(next) }
                ))
                Toggle("Low battery alerts", isOn: Binding(
                    get: { current.notifyLowBattery },
                    set: { var next = current; next.notifyLowBattery = $0; saveAlerts(next) }
                ))
                Toggle("Arrive and leave alerts", isOn: switchBinding(current, \.notifyPlaceAlerts))
                Toggle("Arrival and curfew alerts", isOn: switchBinding(current, \.notifyArrivalAlerts))
                Toggle("Severe weather alerts", isOn: switchBinding(current, \.notifyWeatherAlerts))
            } header: {
                Text("Family alerts")
            } footer: {
                Text("For everyone in the family. Severe weather alerts are tornado, flood and similar warnings from the US National Weather Service for wherever each person is.")
            }
        }
    }

    // MARK: - Work

    private func load() async {
        guard hasFamily else { return }
        await app.loadPlaces()
        do {
            members = try await app.members()
        } catch {
            self.error = errorText(error)
        }
        circles = await app.circles()
        rules = (try? await app.arrivalRules()) ?? []
        if app.isFamilyAdmin { alerts = try? await app.alertSettings() }
    }

    private func saveAlerts(_ next: FamilyAlertSettings) {
        let before = alerts
        alerts = next
        Task {
            do { try await app.saveAlertSettings(next) } catch {
                alerts = before
                self.error = errorText(error)
            }
        }
    }
}

func errorText(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}

func placeSymbol(_ name: String) -> String {
    let lower = name.lowercased()
    if lower.contains("home") || lower.contains("house") { return "house.fill" }
    if lower.contains("work") || lower.contains("office") || lower.contains("job") { return "briefcase.fill" }
    if lower.contains("school") || lower.contains("college") { return "graduationcap.fill" }
    if lower.contains("gym") { return "dumbbell.fill" }
    if lower.contains("church") { return "building.columns.fill" }
    if lower.contains("grandma") || lower.contains("grandpa") || lower.contains("mom") || lower.contains("dad") { return "heart.fill" }
    return "mappin.circle.fill"
}

// MARK: - People

private struct MemberRow: View {
    let member: FamilyMember
    let canInvite: Bool
    let newCode: () -> Void
    var remove: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            PersonAvatar(driver: member.asDriver, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.isYou ? "\(member.name) (you)" : member.name)
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if canInvite && !member.isYou {
                Menu {
                    Button {
                        newCode()
                    } label: {
                        Label(member.phones == 0 ? "Send their invite again" : "Invite another phone", systemImage: "qrcode")
                    }
                    Button(role: .destructive) {
                        remove()
                    } label: {
                        Label("Remove from family", systemImage: "person.badge.minus")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .imageScale(.large)
                }
                .accessibilityLabel("Options for \(member.name)")
            }
        }
    }

    private var status: String {
        var parts: [String] = []
        if member.isAdmin { parts.append("Admin") }
        if member.phones == 0 {
            parts.append("Hasn't joined yet")
        } else {
            parts.append(member.shareLocation ? "Sharing location" : "Location off")
        }
        return parts.joined(separator: " · ")
    }
}

/// Type a name, get an invite.
private struct InviteNewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let made: (Invite) -> Void
    @State private var name = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("Their name", prompt: "Like Sam Rivera", text: $name)
                        .textContentType(.name)
                } footer: {
                    Text("Next you'll get an invite link and a QR code for them.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Invite someone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next") {
                        working = true
                        Task {
                            do {
                                made(try await app.invite(name: name.trimmingCharacters(in: .whitespaces)))
                            } catch {
                                self.error = errorText(error)
                            }
                            working = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The QR code and link that let someone's phone join.
struct InviteCodeView: View {
    @Environment(\.dismiss) private var dismiss
    let invite: Invite

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Invite") { dismiss() }
            ScrollView {
                InvitePanel(invite: invite) { dismiss() }
                    .padding(16)
            }
        }
        .background(Color.hubBackground)
    }
}

enum QRCode {
    /// "H" leaves room for the app icon in the middle.
    static func image(for text: String, correction: String = "M") -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correction
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Places

/// Add or change a place: move the map so the pin is on it, pick its size.
struct PlaceEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    @State private var place: Place
    @State private var camera: MapCameraPosition
    @State private var center: CLLocationCoordinate2D?
    /// The street address where the pin is.
    @State private var pinAddress: String?
    @State private var working = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var choosingLook = false
    @State private var mutedHere = false
    @State private var startedLook = false
    @State private var lookVersion = 0
    @State private var search = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var locating = false
    /// A saved place already at this spot (asks "same place?").
    @State private var sameAs: Place?
    @State private var saveAnyway = false
    @FocusState private var nameFocused: Bool

    init(place: Place, isNew: Bool) {
        self.isNew = isNew
        _place = State(initialValue: place)
        // A fence size a little off one of ours (from an older version or the
        // website) snaps to the nearest one, so the choices don't show twice.
        if let near = Self.sizes.first(where: { abs($0 - place.radiusM) <= max(4, $0 / 10) }) {
            _place = State(initialValue: { var p = place; p.radiusM = near; return p }())
        }
        if isNew && place.latitude == 0 && place.longitude == 0 {
            // Start where the phone last was; "Use current location" refines it.
            if let here = CLLocationManager().location?.coordinate {
                _camera = State(initialValue: .region(MKCoordinateRegion(center: here, latitudinalMeters: Double(place.radiusM) * 5, longitudinalMeters: Double(place.radiusM) * 5)))
                _center = State(initialValue: here)
            } else {
                _camera = State(initialValue: .automatic)
            }
        } else {
            _camera = State(initialValue: .region(MKCoordinateRegion(
                center: place.coordinate,
                latitudinalMeters: Double(place.radiusM) * 5,
                longitudinalMeters: Double(place.radiusM) * 5
            )))
            _center = State(initialValue: place.coordinate)
        }
    }

    /// Fence sizes (radius in meters): about 250, 500, 1,000 and 2,500 ft across.
    private static let sizes: [Int] = [38, 76, 152, 381]
    @State private var nearby: [MKMapItem] = []
    @State private var showNearby = true
    @State private var satellite = false

    private static let presets: [(String, String)] = [("Home", "house.fill"), ("Work", "briefcase.fill"), ("School", "graduationcap.fill"), ("Gym/Activity", "figure.run"), ("Other", "mappin")]

    private var canSave: Bool { !place.name.trimmingCharacters(in: .whitespaces).isEmpty && center != nil && !working }

    var body: some View {
        let form = ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                nameCard
                locationCard
                if !nearby.isEmpty { nearbyCard }
                alertsCard
                if !isNew {
                    Button("Delete this place", role: .destructive) { confirmDelete = true }
                        .font(.rounded(15, .semibold)).frame(maxWidth: .infinity).padding(.top, 4)
                }
                if let error { Text(error).font(.rounded(14)).foregroundStyle(.red) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(Color.hubBackground)
        .saveBar("Save Place", enabled: canSave) { save() }
        .navigationTitle(isNew ? "Add a Place" : place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(!canSave)
            }
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            mutedHere = PlaceMute.isMuted(place)
            // A new place starts with no picked look.
            if isNew && !startedLook {
                startedLook = true
                UserDefaults.standard.removeObject(forKey: PlaceLook.key(place.id))
            }
        }
        .task {
            // Started at a spot (a dropped pin or a suggested place): show its address.
            guard isNew, search.isEmpty, let center, place.latitude != 0 else { return }
            if let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: center.latitude, longitude: center.longitude)).first {
                search = Self.addressLine(MKPlacemark(placemark: mark)) ?? ""
                if place.name.trimmingCharacters(in: .whitespaces).isEmpty, let name = mark.areasOfInterest?.first ?? mark.name, name != mark.thoroughfare {
                    place.name = name
                }
            }
        }
        .task(id: center.map { "\(($0.latitude * 500).rounded()),\(($0.longitude * 500).rounded())" } ?? "") {
            try? await Task.sleep(for: .milliseconds(600))
            await loadNearby()
        }
        .alert(sameAs.map { "Same place as \($0.name)?" } ?? "", isPresented: Binding(get: { sameAs != nil }, set: { if !$0 { sameAs = nil } }), presenting: sameAs) { other in
            Button("Yes, it's \(other.name)") { useExisting(other) }
            Button("No, save a new place") {
                saveAnyway = true
                sameAs = nil
                save()
            }
            Button("Cancel", role: .cancel) { sameAs = nil }
        } message: { other in
            Text(sameMessage(other))
        }
        .confirmationDialog("Delete \(place.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    do {
                        try await app.deletePlace(place)
                        dismiss()
                    } catch { self.error = errorText(error) }
                }
            }
        }

        if isNew {
            NavigationStack { form }
        } else {
            form
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.rounded(13, .medium)).foregroundStyle(.secondary)
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("PLACE NAME")
            HStack(spacing: 12) {
                Button { choosingLook = true } label: {
                    PlaceMarkerView(place: place, size: 40, version: lookVersion)
                        .frame(width: 58, height: 58)
                        .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "pencil")
                                .font(.rounded(9, .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Color.brand, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .offset(x: 4, y: 4)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Change this place's icon or picture")
                TextField("Like Home, Work or School", text: $place.name)
                    .focused($nameFocused)
                    .font(.rounded(17))
                    .padding(.horizontal, 12).frame(height: 46)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.presets, id: \.0) { name, emoji in
                        let on = place.name == name || (name == "Gym/Activity" && place.name == "Gym")
                        Button {
                            // Fill in the name and switch the icon to match.
                            let icon: String
                            switch name {
                            case "Home": icon = "home-blue"
                            case "Work": icon = "work"
                            case "School": icon = "school"
                            case "Gym/Activity": icon = "gym"
                            default: icon = "pin"
                            }
                            if name == "Other" {
                                place.name = ""
                                nameFocused = true
                            } else {
                                place.name = name == "Gym/Activity" ? "Gym" : name
                            }
                            let defaults = UserDefaults.standard
                            defaults.set(icon, forKey: PlaceLook.key(place.id))
                            defaults.set(defaults.integer(forKey: PlaceLook.versionKey) + 1, forKey: PlaceLook.versionKey)
                            lookVersion += 1
                        } label: {
                            Label(name, systemImage: emoji)
                                .font(.system(size: 14, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Color.white : .primary)
                                .padding(.horizontal, 11).frame(height: 32)
                                .background(on ? Color.navy : Color.card, in: Capsule())
                                .overlay(Capsule().stroke(on ? Color.clear : Color.primary.opacity(0.15), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formCard()
        .sheet(isPresented: $choosingLook) {
            PlaceLookPicker(place: place) { lookVersion += 1 }
        }
    }

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("LOCATION")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search an address or place", text: $search)
                    .textContentType(.fullStreetAddress)
                    .submitLabel(.search)
                    .onSubmit { Task { await find() } }
                if searching { ProgressView() }
                if !search.isEmpty {
                    Button { search = ""; results = [] } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .font(.rounded(16))
            .padding(.horizontal, 12).frame(height: 44)
            .background(Color.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            ForEach(results, id: \.self) { item in
                Button { pick(item) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name ?? "Result").font(.rounded(15, .medium)).foregroundStyle(.primary)
                            if let line = Self.addressLine(item.placemark) {
                                Text(line).font(.rounded(12)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            Button {
                // Jump to where you are once. (Following the location kept
                // moving the map and froze the screen.)
                locating = true
                Task {
                    defer { locating = false }
                    guard let spot = await app.safety.currentLocation() else {
                        error = "Couldn't find where you are. Check that Location is allowed for GarageTracker."
                        return
                    }
                    withAnimation {
                        camera = .region(MKCoordinateRegion(center: spot.coordinate, latitudinalMeters: Double(place.radiusM) * 5, longitudinalMeters: Double(place.radiusM) * 5))
                    }
                    center = spot.coordinate
                }
            } label: {
                Label(locating ? "Finding you…" : "Use current location", systemImage: "location")
                    .font(.rounded(15, .medium)).foregroundStyle(.primary)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(locating)
            ZStack {
                Map(position: $camera) {
                    UserAnnotation()
                    if let center {
                        MapCircle(center: center, radius: CLLocationDistance(place.radiusM))
                            .foregroundStyle(Color.brand.opacity(0.18))
                            .stroke(Color.brand, lineWidth: 2)
                    }
                }
                .mapStyle(satellite ? .hybrid : .standard).mapAppearance()
                .onMapCameraChange(frequency: .continuous) { context in
                    center = context.region.center
                }
                Image(systemName: "mappin")
                    .font(.title.bold())
                    .foregroundStyle(.red)
                    .offset(y: -14)
                    .allowsHitTesting(false)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 8) {
                    mapButton(satellite ? "map" : "map.fill") { satellite.toggle() }
                    mapButton("scope") {
                        if let center {
                            withAnimation {
                                camera = .region(MKCoordinateRegion(center: center, latitudinalMeters: Double(place.radiusM) * 5, longitudinalMeters: Double(place.radiusM) * 5))
                            }
                        }
                    }
                }
                .padding(8)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "mappin.circle.fill").foregroundStyle(Color.brand)
                Text(pinAddress ?? "Finding the address…")
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(pinAddress == nil ? .secondary : .primary)
            }
            .task(id: center.map { "\(($0.latitude * 5000).rounded()),\(($0.longitude * 5000).rounded())" } ?? "") {
                // Look the address up once the map settles.
                guard let center else { return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                pinAddress = await SafetyCenter.addressLine(for: CLLocation(latitude: center.latitude, longitude: center.longitude))
            }
            Text("Move the map to adjust the pin. Anyone inside the circle counts as at this place.")
                .font(.rounded(13)).foregroundStyle(.secondary)
            Divider()
            Text("Fence Size: \(sizeLabel(place.radiusM))").font(.rounded(16))
            Picker("Fence size", selection: $place.radiusM) {
                ForEach(sizeChoices, id: \.self) { meters in
                    Text(shortSize(meters)).tag(meters)
                }
            }
            .pickerStyle(.segmented)
        }
        .formCard()
    }

    private var sizeChoices: [Int] {
        Self.sizes.contains(place.radiusM) ? Self.sizes : (Self.sizes + [place.radiusM]).sorted()
    }

    private func mapButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.rounded(15, .semibold)).foregroundStyle(Color.navy)
                .frame(width: 36, height: 36)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var nearbyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { showNearby.toggle() } } label: {
                HStack {
                    heading("NEARBY SUGGESTIONS")
                    Spacer()
                    Image(systemName: showNearby ? "chevron.up" : "chevron.down").font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            if showNearby {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(nearby, id: \.self) { item in
                            Button { pick(item) } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "mappin.circle.fill").foregroundStyle(Color.purple)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(item.name ?? "Place").font(.rounded(13, .semibold)).lineLimit(1)
                                        Text(Self.addressLine(item.placemark) ?? "").font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10).frame(height: 44)
                                .background(Color.chip, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .formCard()
    }

    private var alertsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("NOTIFICATIONS & SCHEDULE").padding(.bottom, 8)
            if !isNew {
                Toggle(isOn: Binding(
                    get: { !mutedHere },
                    set: { on in PlaceMute.set(place, muted: !on); mutedHere = !on }
                )) {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Notify me").font(.rounded(16))
                            Text("Just for you, on this phone").font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: mutedHere ? "bell.slash" : "bell.badge") }
                }
                .padding(.vertical, 8)
                Divider()
            }
            Toggle(isOn: $place.notify.animation()) {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Arrive & leave alerts").font(.rounded(16))
                        Text("For everyone in the group").font(.rounded(12)).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "bell") }
            }
            .padding(.vertical, 8)
            if place.notify {
                Divider()
                Toggle(isOn: Binding(
                    get: { place.alertDays != nil },
                    set: { on in withAnimation { place.alertDays = on ? "1111100" : nil } }
                )) {
                    Label("Only on some days", systemImage: "calendar").font(.rounded(16))
                }
                .padding(.vertical, 8)
                if place.alertDays != nil {
                    DaysPicker(days: Binding(
                        get: { place.alertDays ?? "1111111" },
                        set: { place.alertDays = $0 }
                    ))
                    .padding(.leading, 34).padding(.bottom, 8)
                }
                Divider()
                Toggle(isOn: Binding(
                    get: { place.alertStartMin != nil },
                    set: { on in
                        withAnimation {
                            place.alertStartMin = on ? 7 * 60 : nil
                            place.alertEndMin = on ? 16 * 60 : nil
                        }
                    }
                )) {
                    Label("Only at certain times", systemImage: "clock").font(.rounded(16))
                }
                .padding(.vertical, 8)
                if let start = place.alertStartMin, let end = place.alertEndMin {
                    HStack(spacing: 8) {
                        DatePicker("From", selection: Binding(
                            get: { Weekdays.date(start) },
                            set: { place.alertStartMin = Weekdays.minute($0) }
                        ), displayedComponents: .hourAndMinute).labelsHidden()
                        Text("to").foregroundStyle(.secondary)
                        DatePicker("To", selection: Binding(
                            get: { Weekdays.date(end) },
                            set: { place.alertEndMin = Weekdays.minute($0) }
                        ), displayedComponents: .hourAndMinute).labelsHidden()
                    }
                    .padding(.leading, 34).padding(.bottom, 8)
                }
                Label("Visits are noted on the map at all times; alerts only come during these days and hours.", systemImage: "info.circle.fill")
                    .font(.rounded(12)).foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .formCard()
    }

    private func loadNearby() async {
        guard let center else { return }
        let request = MKLocalPointsOfInterestRequest(center: center, radius: 500)
        let found = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        nearby = Array(found.sorted {
            here.distance(from: CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude))
                < here.distance(from: CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude))
        }.prefix(8))
    }

    private func shortSize(_ meters: Int) -> String { PlacesTab.across(meters) }

    private func find() async {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        searching = true
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let here = center ?? CLLocationManager().location?.coordinate {
            request.region = MKCoordinateRegion(center: here, latitudinalMeters: 80_000, longitudinalMeters: 80_000)
        }
        let found = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        results = Array(found.prefix(5))
        if results.isEmpty { error = "Nothing found for \"\(text)\". Try the full address." } else { error = nil }
    }

    private func pick(_ item: MKMapItem) {
        let spot = item.placemark.coordinate
        withAnimation {
            camera = .region(MKCoordinateRegion(
                center: spot,
                latitudinalMeters: Double(place.radiusM) * 5,
                longitudinalMeters: Double(place.radiusM) * 5
            ))
        }
        center = spot
        if place.name.trimmingCharacters(in: .whitespaces).isEmpty, let name = item.name {
            place.name = name
        }
        // Show where it is: the street address (the name goes in Place name).
        search = Self.addressLine(item.placemark) ?? item.name ?? search
        results = []
    }

    static func addressLine(_ mark: MKPlacemark) -> String? {
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let parts = [street, mark.locality ?? "", mark.administrativeArea ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func sizeLabel(_ meters: Int) -> String { shortSize(meters) + " across" }

    /// A saved place whose circle this spot falls inside.
    private func placeAlreadyHere(_ spot: CLLocationCoordinate2D) -> Place? {
        let here = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        return app.places
            .filter { $0.id != place.id }
            .map { ($0, here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
            .filter { $0.1 <= Double(max($0.0.radiusM, 100)) }
            .min { $0.1 < $1.1 }?.0
    }

    /// "Sam and Jordan are both at Work" style hint.
    private func sameMessage(_ other: Place) -> String {
        let there = app.live.people.filter { $0.atPlace?.caseInsensitiveCompare(other.name) == .orderedSame }.map { $0.driver.name.components(separatedBy: " ").first ?? $0.driver.name }
        let newName = place.name.trimmingCharacters(in: .whitespaces)
        var line = "\(other.name) is already saved here."
        if !there.isEmpty {
            line += " " + ListFormatter.localizedString(byJoining: there) + (there.count == 1 ? " is" : " are") + " there now."
        }
        line += " If it's the same spot, everyone shares one place, so arrive and leave alerts work for each person"
        if !newName.isEmpty && newName.caseInsensitiveCompare(other.name) != .orderedSame && other.name.first?.isNumber == true {
            line += ", and it will be renamed \"\(newName)\"."
        } else {
            line += "."
        }
        return line
    }

    /// Keep the one place. An address name gets the nicer name just typed.
    private func useExisting(_ other: Place) {
        sameAs = nil
        let newName = place.name.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName.caseInsensitiveCompare(other.name) != .orderedSame, other.name.first?.isNumber == true else {
            dismiss(); return
        }
        var renamed = other
        renamed.name = newName
        Task {
            do { try await app.savePlace(renamed, isNew: false); dismiss() } catch { self.error = errorText(error) }
        }
    }

    private func save() {
        guard let center else { return }
        if isNew && !saveAnyway, let other = placeAlreadyHere(center) {
            sameAs = other
            return
        }
        var next = place
        next.name = place.name.trimmingCharacters(in: .whitespaces)
        next.latitude = center.latitude
        next.longitude = center.longitude
        working = true
        Task {
            do {
                try await app.savePlace(next, isNew: isNew)
                if isNew, let saved = app.places.last(where: {
                    $0.name == next.name && abs($0.latitude - next.latitude) < 0.0005 && abs($0.longitude - next.longitude) < 0.0005
                }) {
                    PlaceLook.move(from: next.id, to: saved.id)
                }
                dismiss()
            } catch {
                self.error = errorText(error)
            }
            working = false
        }
    }
}

// MARK: - Circles

// MARK: - Days and arrival rules

/// Seven round day buttons, Monday first, for a "1111100" string.
struct DaysPicker: View {
    @Binding var days: String
    /// Bigger squares that fill the row, with today in our bright blue.
    var big = false
    /// Index of today, Monday first.
    private var today: Int { (Calendar.current.component(.weekday, from: Date()) + 5) % 7 }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                let on = Array(days)[index] == "1"
                Button {
                    var chars = Array(days)
                    chars[index] = on ? "0" : "1"
                    days = String(chars)
                } label: {
                    Text(Weekdays.short[index])
                        .font(.system(size: big ? 17 : 14, weight: .semibold, design: .rounded))
                        .frame(width: big ? nil : 32, height: big ? 42 : 32)
                        .frame(maxWidth: big ? .infinity : nil)
                        .background(on ? (big && index == today ? Color.brand : Color.navy) : Color.card,
                                    in: RoundedRectangle(cornerRadius: big ? 10 : 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: big ? 10 : 8, style: .continuous).stroke(on ? Color.clear : Color.primary.opacity(0.18), lineWidth: 1))
                        .foregroundStyle(on ? .white : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Weekdays.names[index])
                .accessibilityValue(on ? "On" : "Off")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

struct ArrivalRuleEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var rule: ArrivalRule
    let isNew: Bool
    let members: [FamilyMember]
    @State private var error: String?
    @State private var working = false

    init(rule: ArrivalRule, isNew: Bool, members: [FamilyMember]) {
        _rule = State(initialValue: rule)
        self.isNew = isNew
        self.members = members
    }

    private var person: FamilyMember? { members.first { $0.userId == rule.userId } }
    private var place: Place? { app.places.first { $0.id == rule.placeId } }
    private var placeSymbol: String {
        guard let place else { return "mappin" }
        let look = PlaceLook.current(place)
        return PlaceLook.allOptions.first { $0.id == look }?.symbol ?? "mappin"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Picker("Kind", selection: $rule.kind) {
                    Text("Arrival").tag("arrive_by")
                    Text("Curfew").tag("be_at")
                }
                .pickerStyle(.segmented)
                .controlSize(.large)

                CardSection(footer: rule.isCurfew
                    ? "You get an alert if they aren't there at that time."
                    : "You get an alert if they haven't arrived there by that time.") {
                    HStack(spacing: 12) {
                        CardIcon(symbol: "person.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Who").font(.rounded(16, .semibold))
                            if let person {
                                HStack(spacing: 5) {
                                    PersonAvatar(driver: Driver(userId: person.userId, name: person.name, avatarUrl: person.avatarUrl, markerColor: nil, seenAt: nil), size: 18)
                                    Text(person.name).font(.rounded(13)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        Picker("Who", selection: $rule.userId) {
                            ForEach(members) { member in
                                Text(member.isYou ? "\(member.name) (you)" : member.name).tag(member.userId)
                            }
                        }
                        .labelsHidden()
                        .tint(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    CardDivider()
                    HStack(spacing: 12) {
                        CardIcon(symbol: placeSymbol)
                        Text(rule.isCurfew ? "Be at" : "Get to").font(.rounded(16, .semibold))
                        Spacer()
                        Picker(rule.isCurfew ? "Be at" : "Get to", selection: $rule.placeId) {
                            ForEach(app.places) { place in
                                Text(place.name).tag(place.id)
                            }
                        }
                        .labelsHidden()
                        .tint(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    CardDivider()
                    HStack(spacing: 12) {
                        CardIcon(symbol: "clock", tint: .gray)
                        Text(rule.isCurfew ? "At" : "By").font(.rounded(16, .semibold))
                        Spacer()
                        DatePicker(rule.isCurfew ? "At" : "By", selection: Binding(
                            get: { Weekdays.date(rule.minute) },
                            set: { rule.minute = Weekdays.minute($0) }
                        ), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }

                CardSection(symbol: "calendar", title: "Days") {
                    DaysPicker(days: $rule.days, big: true)
                        .padding(.horizontal, 10).padding(.vertical, 12)
                }

                CardSection {
                    Toggle(isOn: $rule.enabled) {
                        HStack(spacing: 12) {
                            CardIcon(symbol: rule.enabled ? "bell.badge" : "bell.slash", tint: rule.enabled ? .brand : .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Alert enabled").font(.rounded(16, .semibold))
                                Text(rule.enabled ? "On" : "Off").font(.rounded(13)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.green)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }

                if !isNew {
                    Button(role: .destructive) {
                        Task {
                            do {
                                try await app.deleteArrivalRule(rule)
                                dismiss()
                            } catch { self.error = errorText(error) }
                        }
                    } label: {
                        Text("Delete this alert")
                            .font(.rounded(16, .semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if let error {
                    Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .cardPage()
        .navigationTitle(isNew ? "New alert" : (rule.isCurfew ? "Curfew" : "Arrival alert"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    working = true
                    Task {
                        do {
                            try await app.saveArrivalRule(rule, isNew: isNew)
                            dismiss()
                        } catch { self.error = errorText(error) }
                        working = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.brand)
                .disabled(working || !rule.days.contains("1"))
            }
        }
    }
}
