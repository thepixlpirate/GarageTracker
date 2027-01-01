import MapKit
import SwiftData
import SwiftUI

/// The live map: everyone sharing their location, vehicles, pets, items and
/// places, with the pull-up panel, the group switcher and the floating buttons.
struct MapScreen: View {
    @Environment(AppModel.self) private var app
    /// The panel is pulled all the way up: it covers the map, so its buttons hide.
    @State private var panelExpanded = false
    @State private var camera: MapCameraPosition = .automatic
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var circles: [CircleInfo] = []
    @State private var placeLookVersion = 0
    @AppStorage("map.circle") private var circleId = 0
    @State private var switcherOpen = false
    @State private var tab: HubTab = .people
    @State private var sheet: HubSheet?
    /// The person whose card is open, for the street view and zooming back out.
    @State private var lookingAt: LivePerson?
    @State private var streetView: MKLookAroundScene?
    /// When they arrived where they are now, for the "here for" bubble.
    @State private var hereSince: Date?
    @State private var sosOpen = false
    @State private var mineOpen = false
    @State private var suggestions: [PlaceSuggestion] = []
    /// A spot picked by pressing and holding on the map.
    @State private var dropped: DroppedPin?

    @AppStorage("map.look") private var look = MapLook.standard.rawValue
    @AppStorage("map.showPlaces") private var showPlaces = true
    /// The one spot pinned with the pin button (kept only on this phone).
    @AppStorage(ParkingPin.key) private var pinData = Data()
    @State private var pinOpen = false
    @State private var pinProblem = false
    @AppStorage("map.showItems") private var showItems = true
    @AppStorage("map.businesses") private var businesses = false
    @AppStorage("map.placeSuggestions") private var showSuggestions = true
    @AppStorage("sos.introSeen") private var sosIntroSeen = false

    private var currentLook: MapLook { MapLook(rawValue: look) ?? .standard }
    private var currentGroup: CircleInfo? { circles.first { $0.id == circleId } }

    /// People on the map, narrowed to the chosen group.
    private var shownPeople: [LivePerson] {
        guard let group = currentGroup else { return app.peopleOnMap }
        let members = Set(group.members.map(\.userId))
        return app.peopleOnMap.filter { members.contains($0.driver.userId) }
    }

    private var parkingPin: ParkingPin? { ParkingPin.decode(pinData) }

    var body: some View {
        ZStack(alignment: .top) {
            MapReader { proxy in
                map
                    // Press and hold anywhere to drop a pin there.
                    .gesture(
                        LongPressGesture(minimumDuration: 0.45)
                            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                            .onEnded { value in
                                guard case let .second(true, drag?) = value,
                                      let spot = proxy.convert(drag.location, from: .local) else { return }
                                withAnimation { dropped = DroppedPin(coordinate: spot) }
                            }
                    )
            }
            .ignoresSafeArea(edges: .top)

            // Bottom panel, with the floating buttons just above it.
            HubPanel(
                tab: $tab,
                title: currentGroup?.name ?? (app.isDemo ? "Rivera family" : "Everyone"),
                people: shownPeople,
                suggestions: showSuggestions ? suggestions : [],
                present: present,
                focus: focus(on:),
                selected: selectedPerson,
                selectedContent: selectedPerson.map { person in
                    AnyView(PersonPanelContent(person: person) { since in hereSince = since }.id(person.id))
                },
                closeSelected: closeSelected,
                expanded: $panelExpanded
            ) {
                if let person = selectedPerson {
                    // Street view (where there is one) rides just above their card.
                    VStack(alignment: .leading, spacing: 10) {
                        if let streetView {
                            StreetViewThumb(scene: streetView)
                                .frame(width: 108, height: 75)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white, lineWidth: 3))
                                .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                                .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                HStack(alignment: .bottom) {
                    if app.safety.lastSent.map({ $0.resolvedAt == nil }) == true { sosPill }
                    Spacer()
                    pinButton
                }
                }
            }


            if selectedPerson != nil {
                HStack {
                    Button(action: closeSelected) {
                        Image(systemName: "chevron.left")
                            .font(.rounded(16, .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 48, height: 43)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    }
                    .accessibilityLabel("Back to everyone")
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .overlay(alignment: .topTrailing) {
                    // The same map buttons as the main map.
                    if !panelExpanded { mapTools.transition(.opacity) }
                }
                .padding(.horizontal, 13)
                .padding(.top, 4)
                .transition(.opacity)
            } else {
            VStack(spacing: 10) {
                HubTopBar(
                    groupName: currentGroup?.name ?? (app.isDemo ? "Rivera family" : "Everyone"),
                    groupAvatars: shownPeople.map(\.driver),
                    subtitle: groupSubtitle,
                    switcherOpen: $switcherOpen,
                    openSettings: { present(.groupSettings) },
                    addPerson: { present(app.hasFamily ? .addPerson : .groupSettings) }
                )
                .overlay(alignment: .topTrailing) {
                    // The map buttons sit at the top right, level with the cog.
                    if !switcherOpen && !panelExpanded {
                        mapTools.padding(.trailing)
                            .transition(.opacity)
                    }
                }
                .zIndex(1)
                if app.iCloudFull, !switcherOpen {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "icloud.slash.fill").font(.rounded(16, .bold)).padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your iCloud storage is full").font(.rounded(15, .bold))
                                Text("Your group can't see your latest location. Free up space in Settings › your name › iCloud.")
                                    .font(.rounded(12)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(Color(red: 0.85, green: 0.45, blue: 0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading)
                    .padding(.trailing, panelExpanded ? 16 : 84)
                }
                if let note = app.serverInvite, !switcherOpen {
                    ServerInviteCard(note: note)
                        .padding(.leading)
                        .padding(.trailing, panelExpanded ? 16 : 84)
                }
                if let badge = app.newBadge, !switcherOpen {
                    NewBadgeCard(badge: badge) { withAnimation(.snappy) { app.dismissNewBadge() } }
                        .padding(.leading)
                        .padding(.trailing, panelExpanded ? 16 : 84)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if app.waitingForApproval, !switcherOpen {
                    approvalBanner(
                        symbol: "hourglass",
                        title: "Waiting for approval",
                        text: "Open GarageTracker on one of your other phones, or ask a group admin, and approve this phone. Then you'll see everyone."
                    )
                    .padding(.leading)
                    .padding(.trailing, panelExpanded ? 16 : 84)
                }
                if let phone = app.phonesWaiting.first, !switcherOpen {
                    VStack(alignment: .leading, spacing: 10) {
                        approvalBanner(
                            symbol: "iphone.badge.exclamationmark",
                            title: "A new phone wants to sign in",
                            text: "\(phone.name)\(phone.owner.map { " as \($0)" } ?? "") signed in with a password. It can't see anyone until it's approved. Don't recognize it? Deny it and change that password."
                        )
                        HStack(spacing: 10) {
                            Button { Task { await app.denyPhone(phone) } } label: {
                                Text("Deny").font(.rounded(15, .bold)).frame(maxWidth: .infinity, minHeight: 42)
                                    .foregroundStyle(.red)
                                    .background(Color.card, in: Capsule())
                            }
                            Button { Task { await app.approvePhone(phone) } } label: {
                                Text("Approve").font(.rounded(15, .bold)).frame(maxWidth: .infinity, minHeight: 42)
                                    .foregroundStyle(.white)
                                    .background(Color.brand, in: Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading)
                    .padding(.trailing, panelExpanded ? 16 : 84)
                }
                if let since = app.offlineSince, !switcherOpen {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash").font(.rounded(12, .bold))
                        Text("Offline · last known spots from \(since.formatted(date: .omitted, time: .shortened))")
                            .font(.rounded(12, .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.navy.opacity(0.9), in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                if switcherOpen {
                    GroupSwitcher(
                        groups: circles,
                        selected: $circleId,
                        newGroup: { present(.newGroup) },
                        addPerson: { present(.addPerson) },
                        manage: { present(.manageGroup($0)) },
                        close: { withAnimation(.spring(duration: 0.3)) { switcherOpen = false } }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                alerts
                if let error = app.refreshError {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .font(.rounded(11))
                        .padding(10)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal)
                }
                Spacer()
            }
            .padding(.top, 4)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: selectedPerson?.id)
        .fontDesign(.rounded)
        .sheet(isPresented: $pinOpen) {
            ParkingPinCard()
                .presentationDetents([.height(250)])
                .presentationBackgroundInteraction(.enabled(upThrough: .height(250)))
        }
        .alert("Can't find where you are yet", isPresented: $pinProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Give it a moment and try again. You can also press and hold anywhere on the map to pick a spot.")
        }
        .sheet(item: $dropped) { pin in
            DroppedPinCard(pin: pin) {
                dropped = nil
                let place = Place(id: 0, name: pin.suggestedName ?? "", latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude, radiusM: 150, notify: true)
                // Let this card finish closing before the next one opens.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    sheet = .newPlace(place)
                }
            }
            .presentationDetents([.height(260)])
            .presentationBackgroundInteraction(.enabled(upThrough: .height(260)))
        }
        .task(id: lookingAt?.driver.userId) {
            streetView = nil
            guard let person = lookingAt, !person.isApproximate, !person.isPaused else { return }
            let scene = try? await MKLookAroundSceneRequest(coordinate: person.coordinate).scene
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { streetView = scene }
        }
        .fullScreenCover(isPresented: $sosOpen) { SOSFlowView(groupName: currentGroup?.name ?? (app.isDemo ? "Rivera family" : nil)) }
        .fullScreenCover(isPresented: $mineOpen) { SOSFlowView(groupName: currentGroup?.name ?? (app.isDemo ? "Rivera family" : nil), startSent: true) }
        .sheet(item: $sheet, onDismiss: reload) { which in
            sheetView(which)
        }
        .task(id: app.hasFamily) { await reloadAsync() }
        // A widget asked to open someone.
        .onChange(of: app.route, initial: true) { _, _ in openRoutedPerson() }
        .onChange(of: app.live.people.count) { _, _ in openRoutedPerson() }
        .onChange(of: app.peopleOnMap, initial: true) { _, people in DriveETA.shared.update(people: people, places: app.places) }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera) {
            if let dropped {
                Annotation("", coordinate: dropped.coordinate, anchor: .bottom) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.rounded(27))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.brand)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                }
            }
            // Your own picture is already on the map as one of the people, so
            // only show the phone's own dot when you aren't.
            if !shownPeople.contains(where: { $0.driver.userId == app.profile?.userId }) {
            UserAnnotation { _ in
                if UserDefaults.standard.string(forKey: MyLook.styleKey) != nil || app.myMapIcon != nil {
                    MyMapMarker(app: app, cars: cars, size: 34)
                } else {
                    ZStack {
                        Circle().fill(.white).frame(width: 22, height: 22)
                        Circle().fill(Color.brand).frame(width: 16, height: 16)
                    }
                    .shadow(color: .black.opacity(0.3), radius: 2)
                }
            }
            }
            if showPlaces {
                // A place with someone at it shows just the person; their card
                // shows the place. Map icons can't be tapped to change them.
                let occupied = Set(shownPeople.compactMap { app.savedPlace(for: $0)?.id })
                ForEach(app.places) { place in
                    MapCircle(center: place.coordinate, radius: CLLocationDistance(place.radiusM))
                        .foregroundStyle(Color.brand.opacity(0.12))
                        .stroke(Color.brand.opacity(0.6), lineWidth: 1.5)
                    if !occupied.contains(place.id) {
                        Annotation(place.name, coordinate: place.coordinate, anchor: .center) {
                            PlaceMarkerView(place: place, version: placeLookVersion, iconOnly: true)
                                .allowsHitTesting(false)
                                .accessibilityLabel(place.name)
                        }
                    }
                }
                if showSuggestions {
                    ForEach(suggestions) { suggestion in
                        Annotation("", coordinate: suggestion.coordinate) {
                            Button {
                                present(.newPlace(Place(id: 0, name: "", latitude: suggestion.latitude, longitude: suggestion.longitude, radiusM: 150, notify: true)))
                            } label: {
                                Image(systemName: "star.fill")
                                    .font(.rounded(11, .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 23, height: 23)
                                    .background(Circle().fill(Color.brandSky))
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                                    .shadow(radius: 2)
                            }
                            .accessibilityLabel("Suggested place")
                        }
                    }
                }
            }
            if let pin = parkingPin {
                Annotation("Your pin", coordinate: pin.coordinate, anchor: .bottom) {
                    Button { pinOpen = true } label: { ParkingPinMarker() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Your pin, dropped \(Format.ago(pin.at))")
                }
                .annotationTitles(.hidden)
            }
            if showItems {
                ForEach(app.items.filter { $0.coordinate != nil }) { item in
                    Annotation(item.name, coordinate: item.coordinate!) {
                        Button {
                            present(.item(item))
                        } label: {
                            Image(systemName: item.symbol)
                                .font(.rounded(11, .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.brandDeep))
                                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                .shadow(radius: 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                ForEach(app.pets.filter { $0.lostLatitude != nil && $0.isLost }) { pet in
                    Annotation("\(pet.name) went missing here", coordinate: CLLocationCoordinate2D(latitude: pet.lostLatitude ?? 0, longitude: pet.lostLongitude ?? 0)) {
                        Button { present(.pet(pet)) } label: { PetAvatar(pet: pet, size: 33) }
                            .buttonStyle(.plain)
                    }
                }
            }
            // The person you're looking at gets a soft circle around their spot.
            if let chosen = lookingAt, let person = shownPeople.first(where: { $0.id == chosen.id }),
               !app.safety.urgent.contains(where: { $0.userId == person.id }) {
                let place = app.savedPlace(for: person)
                MapCircle(center: place?.coordinate ?? person.coordinate,
                          radius: CLLocationDistance(max(place?.radiusM ?? 0, 90)))
                    .foregroundStyle(Color.brand.opacity(0.16))
                    .stroke(Color.brand, lineWidth: 1.5)
            }
            ForEach(shownPeople) { person in
                Annotation(person.driver.name, coordinate: person.coordinate, anchor: .bottom) {
                    Button {
                        focus(on: person.coordinate)
                        present(.person(person))
                    } label: {
                        PersonMarker(person: person, isSelected: person.id == lookingAt?.id, hereSince: person.id == lookingAt?.id ? hereSince : nil,
                                     inTrouble: app.safety.urgent.contains { $0.userId == person.id },
                                     troubleIsCrash: app.safety.urgent.first { $0.userId == person.id }?.kind == "crash",
                                     place: app.savedPlace(for: person))
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(currentLook.style(details: businesses)).mapAppearance()
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .mapDayNight()
    }

    // MARK: Pieces

    /// Alerts that stay on the map until the person who sent them clears
    /// them: SOS and possible crashes in red, missing pets in blue. They sit
    /// left of the map buttons and wrap, so nothing is cut off.
    @ViewBuilder
    private var alerts: some View {
        VStack(spacing: 8) {
            ForEach(app.safety.urgent) { event in
                let mine = event.userId == app.profile?.userId
                alertBanner(
                    symbol: event.kind == "crash" ? "car.side.rear.and.collision.and.car.side.front" : "sos",
                    title: mine ? (event.kind == "crash" ? "Your crash alert is on" : "Your SOS is on") : event.title,
                    detail: mine
                        ? "Your group can see where you are. Tap here to call 911 or text someone."
                        : "Sent \(Format.ago(event.createdAt)). Tap to see where they are.",
                    color: Color(red: 0.86, green: 0.18, blue: 0.2),
                    clear: mine ? { Task { await app.safety.imOK(event) } } : nil
                ) {
                    if mine { mineOpen = true } else if let spot = event.coordinate { focus(on: spot) }
                }
            }
            ForEach(app.pets.filter(\.isLost)) { pet in
                alertBanner(
                    symbol: "pawprint.fill",
                    title: "\(pet.name) is missing",
                    detail: pet.lostSince.map { "Since \($0.formatted(date: .omitted, time: .shortened)). Tap to open \(pet.name)'s profile." } ?? "Tap to open \(pet.name)'s profile.",
                    color: Color.brandDeep,
                    clear: nil
                ) { present(.pet(pet)) }
            }
        }
        .padding(.leading)
        .padding(.trailing, panelExpanded ? 16 : 84)
    }

    private func alertBanner(symbol: String, title: String, detail: String, color: Color,
                             clear: (() -> Void)?, tap: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: tap) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.rounded(16, .bold))
                        .frame(width: 22)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.rounded(15, .bold)).fixedSize(horizontal: false, vertical: true)
                        Text(detail).font(.rounded(12)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let clear {
                Button(action: clear) {
                    Text("I'm safe")
                        .font(.rounded(13, .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    /// Like a road sign: a warning triangle and "SOS", in a white pill.
    /// "3 active • 1 driving" under the group's name.
    private var groupSubtitle: String {
        let now = Date()
        let active = shownPeople.filter { now.timeIntervalSince($0.timestamp) < 15 * 60 }.count
        let driving = shownPeople.filter { $0.isDriving }.count
        return driving > 0 ? "\(active) active • \(driving) driving" : "\(active) active"
    }

    /// The column of map buttons on the right: you, map type, everyone, SOS.
    private var mapTools: some View {
        VStack(spacing: 0) {
            toolButton("location.fill", "Show me") { showMe() }
            Divider().frame(width: 34)
            toolButton("square.3.layers.3d", "Map type and details") { present(.mapType) }
            Divider().frame(width: 34)
            toolButton("viewfinder", "Show everyone") { fitAll() }
            Divider().frame(width: 34)
            Button {
                if sosIntroSeen { sosOpen = true } else { present(.sosIntro) }
            } label: {
                Text("SOS")
                    .font(.rounded(11, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.red, in: Circle())
                    .frame(width: 52, height: 52)
            }
            .accessibilityLabel("SOS")
            .accessibilityHint("Opens SOS, where you hold the button to alert your family")
        }
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    /// Bottom right: drop a pin where you're standing, or go back to your pin.
    private var pinButton: some View {
        let has = parkingPin != nil
        return Button {
            if let pin = parkingPin {
                focus(on: pin.coordinate)
                pinOpen = true
            } else {
                dropPinHere()
            }
        } label: {
            Image(systemName: has ? "mappin" : "mappin.and.ellipse")
                .font(.rounded(19, .semibold))
                .foregroundStyle(has ? .white : Color.brand)
                .frame(width: 52, height: 52)
                .background {
                    if has { Circle().fill(Color.brand) } else { Circle().fill(.regularMaterial) }
                }
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(has ? "Go to your pin" : "Drop a pin where you are")
    }

    private func dropPinHere() {
        guard let here = CLLocationManager().location?.coordinate else {
            pinProblem = true
            return
        }
        ParkingPin.save(ParkingPin(coordinate: here))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        focus(on: here)
    }

    private func toolButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.rounded(19, .semibold))
                .foregroundStyle(.primary)
                .frame(width: 52, height: 52)
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder private var sosPill: some View {
        if let mine = app.safety.lastSent, mine.resolvedAt == nil {
            // Your own alert is still open: end it from here.
            Button {
                Task { await app.safety.imOK() }
            } label: {
                Label("I'm safe", systemImage: "checkmark.shield.fill")
                    .font(.rounded(15, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 41)
                    .background(Color.brand, in: Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        } else {
            sosButton
        }
    }

    private var sosButton: some View {
        Button {
            if sosIntroSeen { sosOpen = true } else { present(.sosIntro) }
        } label: {
            HStack(spacing: 8) {
                GTIcon(name: "sos", symbol: "exclamationmark.triangle", size: 20, template: true)
                    .foregroundStyle(.red)
                Text("SOS").font(.rounded(16, .bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 15)
            .frame(height: 41)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("SOS")
        .accessibilityHint("Opens SOS, where you hold the button to alert your family")
    }

    @ViewBuilder
    private func sheetView(_ which: HubSheet) -> some View {
        switch which {
        case .person(let person):
            PersonDetailView(person: person)
                .presentationDetents([.medium, .large])
        case .groupSettings:
            SettingsScreen(group: currentGroup) { await reloadAsync() }
        case .addPerson:
            AddPersonFlow()
        case .newGroup:
            NewGroupFlow { group in circleId = group.id }
        case .placeLook(let place):
            PlaceLookPicker(place: place) { placeLookVersion += 1 }
                .presentationDetents([.large])
        case .manageGroup(let group):
            NavigationStack {
                GroupManageView(group: group) { await reloadAsync() }
            }
        case .mapType:
            MapTypeSheet(center: CLLocationManager().location?.coordinate)
                .presentationDetents([.medium, .large])
        case .newPlace(let place):
            PlaceEditView(place: place, isNew: true)
        case .editPlace(let place):
            PlaceEditView(place: place, isNew: false)
        case .addPet:
            AddPetFlow()
        case .pet(let pet):
            PetDetailView(pet: pet)
        case .addItem:
            AddItemFlow()
        case .item(let item):
            ItemDetailView(item: item)
                .presentationDetents([.medium, .large])
        case .sosIntro:
            SOSIntroView()
        }
    }

    private func present(_ which: HubSheet) {
        withAnimation { switcherOpen = false }
        // Someone's card opens in the panel, not over the map.
        if case let .person(person) = which {
            select(person)
            return
        }
        if sheet == nil {
            sheet = which
        } else {
            sheet = nil
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                sheet = which
            }
        }
    }

    /// The selected person, kept up to date as they move.
    private var selectedPerson: LivePerson? {
        guard let lookingAt else { return nil }
        return app.peopleOnMap.first { $0.id == lookingAt.id } ?? lookingAt
    }

    private func select(_ person: LivePerson) {
        sheet = nil
        hereSince = nil
        lookingAt = person
        focus(on: person.coordinate)
    }

    /// Back to everyone: close their card and zoom out to the whole group.
    private func closeSelected() {
        lookingAt = nil
        hereSince = nil
        streetView = nil
        // Let the card close first, then glide back out (not jump).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { fitAll(smooth: true) }
    }

    private func openRoutedPerson() {
        guard case let .person(id)? = app.route, let person = app.live.people.first(where: { $0.driver.userId == id }) else { return }
        app.route = nil
        focus(on: person.coordinate)
        present(.person(person))
    }

    private func reload() {
        Task { await reloadAsync() }
    }

    private func reloadAsync() async {
        circles = await app.circles()
        if circleId != 0 && !circles.contains(where: { $0.id == circleId }) { circleId = 0 }
        await app.loadPlaces()
        await app.loadPetsAndItems()
        suggestions = await app.placeSuggestions()
    }

    /// Everyone on the map (not counting you).
    private var allSpots: [CLLocationCoordinate2D] {
        shownPeople.map(\.coordinate)
    }

    private func showMe() {
        withAnimation(.easeInOut) { camera = .userLocation(fallback: .automatic) }
    }

    /// Fit every member of the group on the map, centered in the open part
    /// of the map (below the top buttons and above the panel).
    /// A yellow note at the top of the map about approving phones.
    private func approvalBanner(symbol: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.rounded(16, .bold)).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(15, .bold))
                Text(text).font(.rounded(12)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(12)
        .background(Color(red: 1, green: 0.8, blue: 0.25), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    private func fitAll(smooth: Bool = false) {
        var spots = shownPeople.map(\.coordinate)
        if spots.isEmpty { spots = allSpots }
        if spots.isEmpty, let me = CLLocationManager().location?.coordinate { spots = [me] }
        guard let first = spots.first else { return }
        var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
        for spot in spots.dropFirst() {
            rect = rect.union(MKMapRect(origin: MKMapPoint(spot), size: MKMapSize(width: 0, height: 0)))
        }
        // The open strip of map is about the top 40% of the screen, between the
        // group button and the panel, and the buttons take the right edge.
        let perMeter = MKMapPointsPerMeterAtLatitude(first.latitude)
        let minSide = 600.0 * perMeter
        let screen = UIScreen.main.bounds.size
        let aspect = screen.height / max(screen.width, 1)
        var width = max(rect.size.width, minSide) / 0.72
        var height = max(rect.size.height, minSide) / 0.36
        // Match the screen's shape so MapKit doesn't re-center it.
        if height < width * aspect { height = width * aspect } else { width = height / aspect }
        // Content sits a third of the way down; nudge left of the buttons.
        let padded = MKMapRect(x: rect.midX - width * 0.46, y: rect.midY - height * 0.34, width: width, height: height)
        if smooth {
            withAnimation(.easeInOut(duration: 0.9)) { camera = .region(MKCoordinateRegion(padded)) }
        } else {
            withAnimation(.easeInOut(duration: 0.6)) { camera = .rect(padded) }
        }
    }

    private func focus(on coordinate: CLLocationCoordinate2D) {
        // Aim a little below the spot so it sits above the panel.
        let shifted = CLLocationCoordinate2D(latitude: coordinate.latitude - 0.0025, longitude: coordinate.longitude)
        withAnimation(.easeInOut) {
            camera = .region(MKCoordinateRegion(center: shifted, latitudinalMeters: 900, longitudinalMeters: 900))
        }
    }
}

// MARK: - Labels

enum MapLabel {
    static let liveWindow: TimeInterval = 5 * 60

    /// "Alex · 32 mph", "Alex at Home", "The Truck · Parked", "Sam · 2 hr. ago"
    static func person(_ person: LivePerson, now: Date = Date()) -> String {
        if let note = person.privacyNote { return person.driver.firstName + " · " + note }
        let s = status(at: person.timestamp, speedKmh: person.speedKmh, place: person.atPlace, now: now, parked: false)
        return person.driver.firstName + (s.isPlace ? " at " : " · ") + s.text
    }

    private static func status(
        at time: Date, speedKmh: Double?, place: String?, now: Date, parked: Bool
    ) -> (text: String, isPlace: Bool) {
        let live = now.timeIntervalSince(time) < liveWindow
        if live, let speed = speedKmh, speed >= 5 { return (Format.speed(kmh: speed), false) }
        if let place, !place.isEmpty { return (place, true) }
        if live && parked { return ("Parked", false) }
        return (Format.ago(time, now: now), false)
    }
}

// MARK: - Markers

private struct MarkerLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
    }
}

/// Your pin on the map: a blue map pin with a white dot.
struct ParkingPinMarker: View {
    var body: some View {
        VStack(spacing: -3) {
            ZStack {
                Circle().fill(Color.brand)
                Image(systemName: "mappin").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            Triangle().fill(.white).frame(width: 12, height: 8)
        }
        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
    }
}

/// The card for your pin: where it is, how long ago, and buttons to walk
/// back to it, move it to where you are now, or take it off the map.
struct ParkingPinCard: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ParkingPin.key) private var pinData = Data()
    @State private var title: String?
    @State private var distance: String?

    private var pin: ParkingPin? { ParkingPin.decode(pinData) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your pin").font(.rounded(20, .bold))
                    if let pin {
                        Label(title.map { "\($0) · \(Format.ago(pin.at))" } ?? "Dropped \(Format.ago(pin.at))",
                              systemImage: "mappin.circle")
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let distance {
                        Label(distance, systemImage: "figure.walk").foregroundStyle(.secondary)
                    }
                }
                .font(.rounded(14))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).padding(10)
                        .background(Circle().fill(.quaternary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Button {
                guard let pin else { return }
                let item = MKMapItem(placemark: MKPlacemark(coordinate: pin.coordinate))
                item.name = "My pin"
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            } label: {
                Label("Walk back to it", systemImage: "figure.walk").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            HStack(spacing: 12) {
                Button {
                    if let here = CLLocationManager().location?.coordinate {
                        ParkingPin.save(ParkingPin(coordinate: here))
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        dismiss()
                    }
                } label: {
                    Label("Move here", systemImage: "location.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    ParkingPin.save(nil)
                    dismiss()
                } label: {
                    Label("Remove", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .padding(16)
        .task(id: pin?.at) {
            guard let pin else { return }
            let spot = CLLocation(latitude: pin.latitude, longitude: pin.longitude)
            if let me = CLLocationManager().location {
                let meters = me.distance(from: spot)
                distance = meters < 40 ? "You're here" : "\(Format.distance(km: meters / 1000)) away"
            }
            if let place = try? await CLGeocoder().reverseGeocodeLocation(spot).first {
                let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
                title = street.isEmpty ? (place.name ?? place.locality) : street
            }
        }
    }
}

struct PersonMarker: View {
    let person: LivePerson
    var isSelected = false
    var hereSince: Date?
    /// They sent an SOS (or may have crashed): a pulsing red ring.
    var inTrouble = false
    var troubleIsCrash = false
    /// The saved place they're at, for its picture in the "here for" bubble.
    var place: Place? = nil
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 6) {
            if isSelected && !inTrouble {
                selectedCard
            } else {
                if !inTrouble { callout }
                row
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isSelected)
        .accessibilityElement(children: .combine)
    }

    /// The person you're looking at: their picture, how long they've been
    /// there (or that they're driving), and the place's picture, in a card
    /// that points at their spot. Tapping it only centers the map.
    private var selectedCard: some View {
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        let driving = person.isDriving
        return VStack(spacing: 0) {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(spacing: 6) {
                Group {
                    if (person.driver.markerStyle ?? "").isEmpty || person.driver.markerStyle == "photo" {
                        PersonAvatar(driver: person.driver, size: 52, ring: .white, ringWidth: 1.5)
                    } else {
                        DriverMapIcon(driver: person.driver, size: 52, vin: person.inVin ?? person.carVin)
                    }
                }
                    .overlay(alignment: .bottomTrailing) {
                        if live {
                            Circle().fill(.green).frame(width: 13, height: 13)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .offset(x: 1, y: 1)
                        }
                    }
                VStack(spacing: 0) {
                    if let note = person.privacyNote {
                        Text(note).font(.rounded(13, .semibold))
                    } else if person.movement == .walking || person.movement == .moving {
                        Text(person.movement == .walking ? "Walking" : "On the move").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(Format.speed(kmh: person.speedKmh ?? 0)).font(.rounded(15, .bold)).foregroundStyle(Color.brand)
                    } else if driving {
                        Text("Driving").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(DriveETA.shared.text(for: person.driver.userId) ?? Format.speed(kmh: person.speedKmh ?? 0))
                            .font(.rounded(15, .bold)).foregroundStyle(Color.brand)
                    } else if let hereSince {
                        Text("Here for").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(Self.length(from: hereSince, to: context.date)).font(.rounded(15, .bold))
                    } else {
                        Text("Updated").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(Format.ago(person.timestamp)).font(.rounded(15, .bold))
                    }
                }
                .multilineTextAlignment(.center)
                .lineLimit(1)
                if !driving, let place, PlaceLook.hasPicture(place, person: person.driver.userId) {
                    PlaceMarkerView(place: place, size: 44, personId: person.driver.userId)
                        .frame(width: 60, height: 50)
                }
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
            .frame(minWidth: 96)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(alignment: .bottom) {
                Triangle().fill(Color.card).frame(width: 22, height: 11).offset(y: 10)
            }
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .padding(.bottom, 14)
            // Follow the app's light or dark look, not the map's (the map
            // can be dark after sunset while the app is light).
            .environment(\.colorScheme, AppLook.isDark ? .dark : .light)
        }
            // Their exact spot, under the point of the card.
            VStack(spacing: 0) {
                Circle().fill(Color.brand).frame(width: 16, height: 16)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            }
        }
        .offset(y: 8)
    }

    /// The name and what they're doing, in a bubble above them.
    private var callout: some View {
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        let driving = person.isDriving
        let status: String = person.privacyNote
            ?? (person.movement == .walking ? "Walking" : person.movement == .moving ? "On the move" : nil)
            ?? (driving ? (DriveETA.shared.text(for: person.driver.userId) ?? "Driving \(Format.speed(kmh: person.speedKmh ?? 0))")
                : person.atPlace.map { "At \($0)" } ?? "Updated \(Format.ago(person.timestamp))")
        return VStack(spacing: 1) {
            Text(person.driver.firstName).font(.rounded(12, .bold)).foregroundStyle(.primary)
            Text(status).font(.rounded(11, .medium))
                .foregroundStyle(driving ? Color.brand : person.atPlace != nil ? Color.brandDeep : Color.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }

    private var row: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                if inTrouble {
                    Circle().fill(Color.red.opacity(0.3))
                        .frame(width: (isSelected ? 58 : 40) + 22, height: (isSelected ? 58 : 40) + 22)
                        .scaleEffect(pulse ? 1.15 : 0.85)
                        .offset(x: -11, y: 11)
                        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } }
                }
                DriverMapIcon(driver: person.driver, size: isSelected ? 58 : 40, vin: person.inVin ?? person.carVin)
                    .overlay(Circle().stroke(Color.red, lineWidth: inTrouble ? 3 : 0))
                if isSelected, let battery = person.batteryPct {
                    BatteryChip(percent: battery, charging: person.charging == true)
                        .scaleEffect(0.85)
                        .offset(x: -14, y: 8)
                }
            }
            if isSelected, let hereSince {
                // "Here for 3 hr, 31 min"
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(spacing: 8) {
                        if let place, PlaceLook.hasPicture(place, person: person.driver.userId) {
                            PlaceMarkerView(place: place, size: 30, personId: person.driver.userId)
                                .frame(width: 46, height: 40)
                        } else {
                            Image(systemName: person.atPlace?.lowercased().contains("home") == true ? "house.fill" : "mappin.circle.fill")
                                .font(.rounded(15)).foregroundStyle(Color.brand)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text("here for").font(.rounded(10)).foregroundStyle(.secondary)
                            Text(Self.length(from: hereSince, to: context.date)).font(.rounded(12, .bold))
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                }
            } else if inTrouble {
                Label(troubleIsCrash ? "Crash?" : "SOS", systemImage: troubleIsCrash ? "car.side.rear.and.collision.and.car.side.front" : "exclamationmark.triangle.fill")
                    .font(.rounded(11, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.red, in: Capsule())
            }
        }
    }

    static func length(from start: Date, to end: Date) -> String {
        let minutes = max(1, Int(end.timeIntervalSince(start) / 60))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) hr, \(minutes % 60) min"
    }
}

// MARK: - Dropped pin

/// A spot chosen by pressing and holding on the map.
struct DroppedPin: Identifiable, Equatable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    var suggestedName: String?

    static func == (a: DroppedPin, b: DroppedPin) -> Bool { a.id == b.id }
}

/// What's at a dropped pin: the address, how far away it is, and buttons to
/// save it as a place or get directions.
struct DroppedPinCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pin: DroppedPin
    let save: () -> Void
    @State private var title: String?
    @State private var area: String?
    @State private var distance: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title ?? "Dropped pin")
                        .font(.title3.bold())
                        .lineLimit(2)
                    if let distance {
                        Label(distance, systemImage: "arrow.triangle.turn.up.right.circle")
                            .foregroundStyle(.secondary)
                    }
                    if let area {
                        Label(area, systemImage: "mappin.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(10)
                        .background(Circle().fill(.quaternary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            HStack(spacing: 12) {
                if app.hasFamily {
                    Button {
                        save()
                    } label: {
                        Label("Save place", systemImage: "mappin.and.ellipse")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: pin.coordinate))
                    item.name = title
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                } label: {
                    Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            if !app.hasFamily {
                Text("Save places to get arrive and leave alerts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .task(id: pin.id) {
            let spot = CLLocation(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)
            if let me = CLLocationManager().location {
                distance = "\(Format.distance(km: me.distance(from: spot) / 1000)) away"
            }
            if let place = try? await CLGeocoder().reverseGeocodeLocation(spot).first {
                let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
                title = street.isEmpty ? (place.name ?? place.postalCode) : street
                area = [place.locality, place.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            }
        }
    }
}


/// A small downward point, for a card that points at a spot on the map.
struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}


/// Whether the app itself is showing dark (its own setting, or the iPhone's).
enum AppLook {
    @MainActor static var isDark: Bool {
        switch UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        case "dark": return true
        case "light": return false
        default: return UIScreen.main.traitCollection.userInterfaceStyle == .dark
        }
    }
}


/// Someone in your iCloud group added a server: also save a copy there?
struct ServerInviteCard: View {
    @Environment(AppModel.self) private var app
    let note: CloudFamily.ServerInviteNote
    @State private var working = false
    @State private var problem: String?

    private var host: String { URL(string: note.server)?.host ?? note.server }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "server.rack").font(.rounded(16, .bold)).foregroundStyle(Color.brand)
                    .frame(width: 34, height: 34).background(Color.brand.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(note.from.split(separator: " ").first.map(String.init) ?? note.from) added a family server")
                        .font(.rounded(15, .bold))
                    Text("Also save a copy of your location, drives and garage on \(host)? It adds their website and history. The app keeps working the same through iCloud either way.")
                        .font(.rounded(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let problem { Text(problem).font(.rounded(12, .semibold)).foregroundStyle(Color.important) }
            HStack(spacing: 10) {
                Button { app.snoozeServerInvite(note) } label: {
                    Text("Not now").font(.rounded(14, .bold)).frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(.primary).background(Color.chip, in: Capsule())
                }
                Button {
                    Task {
                        working = true
                        do { try await app.acceptServerInvite(note) } catch {
                            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        }
                        working = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        if working { ProgressView().tint(.white) }
                        Text("Save a copy").font(.rounded(14, .bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(.white).background(Color.brand, in: Capsule())
                }
                .disabled(working)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
}
