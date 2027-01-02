import MapKit
import SwiftUI

// The pull-up panel over the map with People, Pets & items and Places, and
// the bar across the top (settings, group switcher, add a person).

enum HubTab: String, CaseIterable, Identifiable {
    case people, pets, items, places
    var id: String { rawValue }
    var title: String {
        switch self {
        case .people: return "People"
        case .pets: return "Pets"
        case .items: return "Items"
        case .places: return "Places"
        }
    }
    var symbol: String {
        switch self {
        case .people: return "person.2.fill"
        case .pets: return "pawprint.fill"
        case .items: return "key.fill"
        case .places: return "mappin.and.ellipse"
        }
    }
}

/// Everything the map can open over itself.
enum HubSheet: Identifiable {
    case person(LivePerson)
    case groupSettings
    case addPerson
    case newGroup
    case joinGroup
    case mapType
    case newPlace(Place)
    case editPlace(Place)
    case addPet
    case pet(Pet)
    case addItem
    case item(TrackedItem)
    case sosIntro
    case manageGroup(CircleInfo)
    case placeLook(Place)

    var id: String {
        switch self {
        case .person(let p): return "person-\(p.id)"
        case .groupSettings: return "groupSettings"
        case .addPerson: return "addPerson"
        case .newGroup: return "newGroup"
        case .joinGroup: return "joinGroup"
        case .mapType: return "mapType"
        case .newPlace: return "newPlace"
        case .editPlace(let p): return "place-\(p.id)"
        case .addPet: return "addPet"
        case .pet(let p): return "pet-\(p.id)"
        case .addItem: return "addItem"
        case .item(let i): return "item-\(i.id)"
        case .sosIntro: return "sosIntro"
        case .manageGroup(let g): return "group-\(g.id)"
        case .placeLook(let p): return "look-\(p.id)"
        }
    }
}

// MARK: - Top bar

struct HubTopBar: View {
    @Environment(AppModel.self) private var app
    let groupName: String
    let groupAvatars: [Driver]
    /// "3 active • 1 driving"
    var subtitle: String? = nil
    @Binding var switcherOpen: Bool
    var openSettings: () -> Void
    var addPerson: () -> Void
    /// "Show everyone", in the top right (nil hides it).
    var showEveryone: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            FloatingCircleButton(symbol: "gearshape.fill", label: "Settings", custom: "map-settings", action: openSettings)
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(duration: 0.35)) { switcherOpen.toggle() }
            } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 8) {
                        Circle().fill(Color.green).frame(width: 9, height: 9)
                        Text(groupName)
                            .font(.rounded(14, .bold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.rounded(11, .bold))
                            .rotationEffect(.degrees(switcherOpen ? 180 : 0))
                    }
                    if let subtitle {
                        Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: subtitle == nil ? 50 : 58)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Group: \(groupName)")
            .accessibilityHint("Switch groups or make a new one")
            Spacer(minLength: 0)
            // Same width as the cog, so the group name stays centered.
            Color.clear.frame(width: 52, height: 52)
        }
        .padding(.horizontal)
    }
}

/// The drop-down list of groups under the top bar.
struct GroupSwitcher: View {
    @Environment(AppModel.self) private var app
    let groups: [CircleInfo]
    @Binding var selected: Int
    var newGroup: () -> Void
    /// Join someone else's group with their invite code.
    var joinGroup: () -> Void = {}
    var addPerson: () -> Void
    /// Add or remove people, rename, or leave.
    var manage: (CircleInfo) -> Void = { _ in }
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row(id: 0, name: "Everyone", subtitle: "Everyone in your groups", members: app.peopleOnMap.map(\.driver))
            ForEach(groups) { group in
                Divider().padding(.leading, 20)
                HStack(spacing: 0) {
                    row(id: group.id, name: group.name, subtitle: subtitle(group), members: drivers(group))
                    Button {
                        close()
                        manage(group)
                    } label: {
                        Image(systemName: "person.2.badge.gearshape.fill")
                            .font(.rounded(14, .semibold))
                            .foregroundStyle(Color.brand)
                            .frame(width: 36, height: 36)
                            .background(Color.chip, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Manage \(group.name): add or remove people")
                    .padding(.trailing, 14)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button {
                    close()
                    newGroup()
                } label: {
                    Label("New group", systemImage: "plus")
                }
                .buttonStyle(.pill(.strong))
                Button {
                    close()
                    joinGroup()
                } label: {
                    Label("Join", systemImage: "person.2.badge.plus")
                }
                .buttonStyle(.pill(.soft))
                .accessibilityLabel("Join a group with an invite code")
                Button {
                    close()
                    addPerson()
                } label: {
                    Label("Invite", systemImage: "person.badge.plus")
                }
                .buttonStyle(.pill(.soft))
            }
            .padding(11)
        }
        .background(Color.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
        .padding(.horizontal)
    }

    private func subtitle(_ group: CircleInfo) -> String {
        var parts = ["\(group.members.count) \(group.members.count == 1 ? "person" : "people")"]
        if group.isLight { parts.append("Live location only") }
        if let ends = group.endsAt { parts.append("Ends \(ends.formatted(date: .abbreviated, time: .shortened))") }
        return parts.joined(separator: " · ")
    }

    private func drivers(_ group: CircleInfo) -> [Driver] {
        group.members.map { member in
            app.live.people.first { $0.driver.userId == member.userId }?.driver
                ?? Driver(userId: member.userId, name: member.name, avatarUrl: nil, markerColor: nil, seenAt: nil)
        }
    }

    private func row(id: Int, name: String, subtitle: String, members: [Driver]) -> some View {
        Button {
            selected = id
            close()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.rounded(14, .bold))
                    Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                AvatarStack(drivers: members)
                if selected == id {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand).font(.title3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Up to four overlapping faces, then "+3".
struct AvatarStack: View {
    let drivers: [Driver]
    var size: CGFloat = 30
    /// How many faces before "+2".
    var most = 4

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(drivers.prefix(most), id: \.userId) { driver in
                PersonAvatar(driver: driver, size: size)
                    .overlay(Circle().stroke(Color.card, lineWidth: 2))
            }
            if drivers.count > most {
                Text("+\(drivers.count - most)")
                    .font(.rounded(10, .bold))
                    .frame(width: size, height: size)
                    .background(Color.chip, in: Circle())
                    .overlay(Circle().stroke(Color.card, lineWidth: 2))
            }
        }
    }
}

// MARK: - Pull-up panel

struct HubPanel<Accessory: View>: View {
    @Environment(AppModel.self) private var app
    @Binding var tab: HubTab
    let title: String
    let people: [LivePerson]
    let suggestions: [PlaceSuggestion]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void
    /// Someone whose card is open in the panel (instead of the tabs).
    var selected: LivePerson?
    var selectedContent: AnyView?
    /// Swiping their card all the way down closes it.
    var closeSelected: () -> Void
    /// Set while the panel is pulled all the way up, so the map's buttons step aside.
    var expanded: Binding<Bool>? = nil
    /// Buttons that float just above the panel (SOS, map type, add).
    @ViewBuilder var accessory: () -> Accessory

    enum Height { case low, middle, high }
    @State private var height: Height = .middle {
        didSet { expanded?.wrappedValue = height == .high }
    }
    @GestureState private var handleDrag: CGFloat = 0
    /// How far the list is being pulled to move the panel (not scroll it).
    @State private var listDrag: CGFloat = 0
    /// Whether this touch on the list moves the panel (decided when it starts).
    @State private var listMovesPanel: Bool?
    /// When the list last moved the panel: a tap right after is the end of
    /// that drag, not a tap on whoever was under the finger.
    @State private var lastPanelMove = Date.distantPast
    /// The list is scrolled to its very top.
    @State private var atTop = true
    /// The timeline day that has taken the name's place at the top.
    @State private var stickyDay: Date?
    @State private var drivingFor: Driver?
    /// The little bubble under the distance or battery pill.
    @State private var pillBubble: PillBubble?
    enum PillBubble { case distance, battery }
    private var drag: CGFloat { handleDrag + listDrag }

    var body: some View {
        GeometryReader { geo in
            let full = geo.size.height
            let target = panelHeight(height, full: full)
            let shown = min(full * 0.9, max(200, target - drag))
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    if let person = selected {
                        // Room for the distance and battery pills (drawn over the
                        // photo below, so they stretch in front of it).
                        Color.clear.frame(height: 42)
                        // The name right under their photo, then the buttons.
                        // Their name, until a day in their timeline scrolls up:
                        // then that day takes its place, and each earlier day
                        // pushes the one before it out (like Life360).
                        ZStack {
                            if let day = stickyDay {
                                DayPill(date: day) {
                                    NotificationCenter.default.post(name: .timelineCalendar, object: nil)
                                }
                                .id(day)
                                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                        removal: .move(edge: .top).combined(with: .opacity)))
                            } else {
                                Text(person.driver.name)
                                    .font(.rounded(24, .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(maxWidth: .infinity)
                                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                            removal: .move(edge: .top).combined(with: .opacity)))
                            }
                        }
                        .frame(height: 44)
                        .clipped()
                        .animation(.snappy(duration: 0.28), value: stickyDay)
                        .padding(.horizontal, 20)
                        .padding(.top, -2)
                        PersonActionBar(person: person)
                            .zIndex(2)
                        .onChange(of: person.id) { _, _ in pillBubble = nil }
                    } else {
                        Capsule()
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 33, height: 4)
                            .padding(.top, 8)
                            .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tab == .people ? title : tab.title)
                                .font(.rounded(23, .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .contentTransition(.opacity)
                            if tab == .people {
                                Text("\(people.count) \(people.count == 1 ? "member" : "members") • Live location")
                                    .font(.rounded(12)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(HubTab.allCases) { option in
                                    Button {
                                        withAnimation(.snappy) {
                                            tab = option
                                            if height == .low { height = .middle }
                                        }
                                    } label: {
                                        HStack(spacing: 7) {
                                            GTIcon(name: "hub-\(option.rawValue)", symbol: option.symbol, size: 15, template: true)
                                            Text(option.title).font(.rounded(13, .semibold))
                                        }
                                        .padding(.horizontal, 13)
                                        .frame(height: 34)
                                        .foregroundStyle(tab == option ? Color.white : .primary)
                                        .background(tab == option ? Color.navy : Color.chip, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(tab == option ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
                .gesture(panelDrag(target: target, full: full))
                .zIndex(2)

                ScrollViewReader { proxy in
                ScrollView {
                    Color.clear.frame(height: 0).id("panelTop")
                        .background(GeometryReader { g in
                            Color.clear.preference(key: PanelScrollTop.self, value: g.frame(in: .named("panelScroll")).minY)
                        })
                    VStack(spacing: 10) {
                        if let selectedContent {
                            selectedContent
                        } else {
                        switch tab {
                        case .people: PeopleTab(people: people, present: tapPresent, focus: tapFocus)
                        case .pets: PetsTab(present: tapPresent)
                        case .items: ItemsTab(present: tapPresent, focus: tapFocus)
                        case .places: PlacesTab(suggestions: suggestions, present: tapPresent, focus: tapFocus)
                        }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                }
                .coordinateSpace(name: "panelScroll")
                .onPreferenceChange(StickyDayKey.self) { day in
                    let next = selected == nil ? nil : day
                    if next != stickyDay { stickyDay = next }
                }
                .onReceive(NotificationCenter.default.publisher(for: .timelineExpand)) { _ in
                    withAnimation(.spring(duration: 0.4)) { height = .high }
                }
                .onPreferenceChange(PanelScrollTop.self) { value in
                    // iOS 18 reports the scroll position itself (more reliable).
                    if #unavailable(iOS 18) { atTop = value >= -1 }
                }
                .modifier(ScrollTopTracker(atTop: $atTop))
                // Until it's fully open, dragging anywhere on the panel moves
                // it (like pulling up a sheet). Fully open, the list scrolls,
                // and pulling down from the top of the list lowers the panel.
                .scrollDisabled(height != .high || listMovesPanel == true)
                .simultaneousGesture(listGesture(full: full))
                .onChange(of: height) { _, new in
                    // Lowered: go back to the top so nothing is left half-scrolled.
                    if new != .high { withAnimation(.snappy) { proxy.scrollTo("panelTop", anchor: .top) } }
                }
                }
            }
            .frame(height: shown, alignment: .top)
            .frame(maxWidth: .infinity)
            .background(
                Color.hubBackground
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            )
            .sheet(item: $drivingFor) { driver in
                InsightsSheet(personId: driver.userId)
            }
            .overlay(alignment: .top) {
                // Their photo in a bump at the top of the card: tap it for their drives.
                if let person = selected {
                    Button { drivingFor = person.driver } label: {
                        PersonAvatar(driver: person.driver, size: 80, ring: .clear)
                            .padding(5)
                            .background(Color.hubBackground, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .offset(y: -40)
                    .accessibilityLabel("\(person.driver.name)'s drives")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) {
                if let person = selected { cornerPills(person) }
            }
            .overlay(alignment: .top) {
                // Sits just above the panel and rides up and down with it.
                accessory()
                    .padding(.horizontal)
                    .alignmentGuide(.top) { $0[.bottom] + 12 }
                    .opacity(shown > full * 0.7 ? 0 : 1)
                    .offset(y: selected == nil ? 0 : -6)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .animation(.interactiveSpring, value: drag)
        }
        .onChange(of: selected?.id) { _, _ in
            stickyDay = nil
            withAnimation(.spring(duration: 0.4)) { height = .middle }
        }
    }

    /// Move the map, unless the finger was really dragging the panel.
    private func tapFocus(_ coordinate: CLLocationCoordinate2D) {
        guard Date().timeIntervalSince(lastPanelMove) > 0.4 else { return }
        focus(coordinate)
    }

    /// Open what was tapped, unless the finger was really dragging the panel.
    private func tapPresent(_ item: HubSheet) {
        guard Date().timeIntervalSince(lastPanelMove) > 0.4 else { return }
        present(item)
    }

    /// "Active now • Driving", "Active now", "Seen 2 hr ago".
    private func personState(_ person: LivePerson) -> String {
        let age = Date().timeIntervalSince(person.timestamp)
        let driving = person.isDriving
        if age < 15 * 60 { return driving ? "Active now • Driving" : "Active now" }
        return "Seen \(Format.ago(person.timestamp))"
    }

    /// Where you are: this phone's last spot, or else your own dot on the map.
    private var myLocation: CLLocation? {
        if let here = CLLocationManager().location { return here }
        guard let me = app.live.people.first(where: { $0.driver.userId == app.profile?.userId }) else { return nil }
        return CLLocation(latitude: me.latitude, longitude: me.longitude)
    }

    /// How far they are from you, like "4.2 mi". Nothing for yourself.
    private func distanceText(_ person: LivePerson) -> String? {
        guard person.driver.userId != app.profile?.userId,
              let me = myLocation else { return nil }
        let meters = me.distance(from: CLLocation(latitude: person.latitude, longitude: person.longitude))
        if Format.usesMiles {
            let miles = meters / 1609.344
            if miles < 0.1 { return "\(Int((meters * 3.28084 / 50).rounded() * 50)) ft" }
            return miles < 10 ? String(format: "%.1f mi", miles) : "\(Int(miles.rounded())) mi"
        }
        let km = meters / 1000
        if km < 0.1 { return "\(Int((meters / 10).rounded() * 10)) m" }
        return km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km"
    }

    /// Distance and battery in the top corners beside their photo; tapping
    /// one stretches it (toward the middle, in front of the photo) to say more.
    @ViewBuilder private func cornerPills(_ person: LivePerson) -> some View {
        // Distance and battery in the top corners beside their photo;
        // tapping one stretches it (toward the middle) to say more.
        HStack(alignment: .top, spacing: 8) {
            if let away = distanceText(person) {
                Button { toggleBubble(.distance) } label: {
                    pill(pillBubble == .distance ? "\(person.driver.firstName) is \(distanceWords(person) ?? away) from you" : away,
                         symbol: "mappin", color: .primary)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("\(person.driver.firstName) is \(distanceWords(person) ?? away) from you")
            }
            Spacer(minLength: 0)
            if let battery = person.batteryPct {
                let charging = person.charging == true
                Button { toggleBubble(.battery) } label: {
                    pill(pillBubble == .battery ? batteryWords(person, battery: battery, charging: charging) : "\(Int(battery))%",
                         symbol: BatterySymbol.name(battery, charging: charging),
                         color: charging ? Color.green : battery <= 15 ? Color.red : Color.primary)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(batteryWords(person, battery: battery, charging: charging))
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 14)
    }

    private func toggleBubble(_ which: PillBubble) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) {
            pillBubble = pillBubble == which ? nil : which
        }
        guard pillBubble == which else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            if pillBubble == which { withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { pillBubble = nil } }
        }
    }

    /// A speech bubble that pops (inflates) out of the pill, pointing up at it.
    private func bubble(_ text: String, tailX: CGFloat, leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
            Triangle()
                .fill(Color.card)
                .frame(width: 16, height: 9)
                .rotationEffect(.degrees(180))
                .padding(leading ? .leading : .trailing, tailX - 8)
            Text(text)
                .font(.rounded(14, .semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(leading ? .leading : .trailing)
                .fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        .alignmentGuide(.bottom) { $0[.top] - 6 }
        .transition(.scale(scale: 0.05, anchor: leading ? .topLeading : .topTrailing).combined(with: .opacity))
        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { pillBubble = nil } }
    }

    /// "43 miles", "250 feet", "1.2 kilometers".
    private func distanceWords(_ person: LivePerson) -> String? {
        guard let me = myLocation else { return nil }
        let meters = me.distance(from: CLLocation(latitude: person.latitude, longitude: person.longitude))
        if Format.usesMiles {
            let miles = meters / 1609.344
            if miles < 0.1 { return "about \(Int((meters * 3.28084 / 50).rounded() * 50)) feet" }
            let value = miles < 10 ? String(format: "%.1f", miles) : "\(Int(miles.rounded()))"
            return "\(value) \(value == "1.0" ? "mile" : "miles")"
        }
        let km = meters / 1000
        if km < 0.1 { return "about \(Int((meters / 10).rounded() * 10)) meters" }
        return (km < 10 ? String(format: "%.1f", km) : "\(Int(km.rounded()))") + " kilometers"
    }

    /// "Charging for 25 min · 41%" or "Not charging · 41%".
    private func batteryWords(_ person: LivePerson, battery: Double, charging: Bool) -> String {
        guard charging else { return "Battery not charging - \(Int(battery))%" }
        let since = ChargeWatch.since(person.driver.userId) ?? person.timestamp
        let minutes = Int(Date().timeIntervalSince(since) / 60)
        if minutes < 2 { return "Charging now - \(Int(battery))%" }
        let span = minutes < 60 ? "\(minutes) min" : "\(minutes / 60) hr\(minutes % 60 > 0 ? " \(minutes % 60) min" : "")"
        return "Charging for \(span) - \(Int(battery))%"
    }

    private func pill(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.rounded(14, .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .contentTransition(.opacity)
            .padding(.horizontal, 12).frame(height: 34)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    /// Dragging the top of the panel always moves it.
    private func panelDrag(target: CGFloat, full: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($handleDrag) { value, state, _ in state = value.translation.height }
            .onEnded { value in settle(translation: value.translation.height, velocity: value.velocity.height, full: full) }
    }

    /// Dragging the list moves the panel unless it's fully open and the list
    /// is scrolled down (then it scrolls). Fully open, a pull down only moves
    /// the panel when the list was already at its very top as the touch began,
    /// and the pull is mostly up and down.
    private func listGesture(full: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if listMovesPanel == nil {
                    let down = value.translation.height > 0
                    let vertical = abs(value.translation.height) > abs(value.translation.width)
                    listMovesPanel = height != .high || (atTop && down && vertical)
                }
                if listMovesPanel == true {
                    listDrag = value.translation.height
                    if abs(value.translation.height) > 6 { lastPanelMove = Date() }
                }
            }
            .onEnded { value in
                if listMovesPanel == true {
                    settle(translation: value.translation.height, velocity: value.velocity.height, full: full)
                }
                listDrag = 0
                listMovesPanel = nil
            }
    }

    /// Where the panel ends up: a quick flick goes to the next stop in that
    /// direction; a slow drag goes to the nearest stop.
    private func settle(translation: CGFloat, velocity: CGFloat, full: CGFloat) {
        let end = panelHeight(height, full: full) - translation
        let projected = end - velocity * 0.18
        // Someone's card only shrinks to its smallest size; the back button closes it.
        let options: [Height] = [.low, .middle, .high]
        var best = options.min { abs(panelHeight($0, full: full) - projected) < abs(panelHeight($1, full: full) - projected) } ?? .middle
        if best == height, abs(velocity) > 300, let i = options.firstIndex(of: height) {
            best = options[max(0, min(2, i + (velocity < 0 ? 1 : -1)))]
        }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) {
            height = best
            listDrag = 0
        }
    }

    private func panelHeight(_ height: Height, full: CGFloat) -> CGFloat {
        switch height {
        case .low: return 200
        case .middle: return max(340, full * 0.44)
        case .high: return full * 0.88
        }
    }
}

/// A plain list row on the panel: icon, two lines, optional chevron.
struct HubRow<Icon: View>: View {
    let title: String
    let subtitle: String?
    var badge: String? = nil
    var badgeColor: Color = .red
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        HStack(spacing: 10) {
            icon()
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.rounded(14, .bold)).lineLimit(1)
                    if let badge {
                        Text(badge)
                            .font(.rounded(9, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(badgeColor, in: Capsule())
                    }
                }
                if let subtitle {
                    Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
        }
        .card(padding: 14, radius: 22)
        .contentShape(Rectangle())
    }
}

/// "Add a person" style rows: a round + and a label.
struct HubAddRow: View {
    let title: String
    var symbol: String = "plus"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.rounded(15, .bold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 39, height: 39)
                    .background(Color.brand.opacity(0.14), in: Circle())
                Text(title).font(.rounded(14, .bold))
                Spacer()
            }
            .card(padding: 14, radius: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tabs

private struct PeopleTab: View {
    @Environment(AppModel.self) private var app
    let people: [LivePerson]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void
    /// Family members the map has no spot for yet, so they're still listed.
    @State private var waiting: [FamilyMember] = []

    var body: some View {
        if !app.hasFamily {
            VStack(alignment: .leading, spacing: 8) {
                Label("See your family here", systemImage: "person.2.fill").font(.rounded(14, .bold))
                Text("Your vehicles, drives, pets, items and places work on this phone by itself. Invite your family to see each other on the map.")
                    .font(.rounded(12))
                    .foregroundStyle(.secondary)
                Button("Open Settings") { present(.groupSettings) }
                    .buttonStyle(.pill(.brand))
                    .padding(.top, 4)
            }
            .card()
        }
        Color.clear.frame(height: 0)
            .task(id: people.map(\.driver.userId)) { await findWaiting() }
        ForEach(people) { person in
            Button {
                focus(person.coordinate)
                present(.person(person))
            } label: {
                PersonListRow(person: person, inTrouble: app.safety.urgent.contains { $0.userId == person.id })
            }
            .buttonStyle(.plain)
        }
        ForEach(waiting) { member in
            HStack(spacing: 12) {
                PersonAvatar(driver: member.asDriver, size: 50)
                    .opacity(0.6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(member.name).font(.rounded(16, .bold))
                    Text(member.phones == 0 ? "Hasn't joined yet"
                         : member.shareLocation ? "No location yet. Opening GarageTracker on their phone sends it."
                         : "Not sharing their location")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .card()
        }
        if app.hasFamily {
            HubAddRow(title: "Add a person", symbol: "person.badge.plus") { present(.addPerson) }
        }
    }

    /// Only when there are no groups: with groups, the family list includes
    /// people you're not meant to see.
    private func findWaiting() async {
        guard app.hasFamily, !app.isDemo else { waiting = []; return }
        guard await app.circles().isEmpty, let members = try? await app.members() else { waiting = []; return }
        let shown = Set(people.map(\.driver.userId))
        waiting = members.filter { !$0.isYou && !shown.contains($0.userId) }
    }

    private func statusLine(_ person: LivePerson) -> String {
        if let note = person.privacyNote { return note }
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        if live, let speed = person.speedKmh {
            switch person.movement {
            case .driving: return "Driving · \(Format.speed(kmh: speed))"
            case .moving: return "On the move · \(Format.speed(kmh: speed))"
            case .walking: return "Walking"
            case .still: break
            }
        }
        if let place = person.atPlace { return "At \(place) · updated \(Format.ago(person.timestamp))" }
        return "Updated \(Format.ago(person.timestamp))"
    }
}

private struct PetsTab: View {
    @Environment(AppModel.self) private var app
    var present: (HubSheet) -> Void

    var body: some View {
        ForEach(app.pets) { pet in
            Button { present(.pet(pet)) } label: {
                HubRow(title: pet.name, subtitle: petLine(pet), badge: pet.isLost ? "LOST" : nil) {
                    PetAvatar(pet: pet, size: 43)
                }
            }
            .buttonStyle(.plain)
        }
        HubAddRow(title: "Add a pet", symbol: "pawprint.fill") { present(.addPet) }
        Text("Keep their details, daily walks and meals with reminders, and tell your family fast if they get out.")
            .font(.rounded(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func petLine(_ pet: Pet) -> String {
        if let since = pet.lostSince { return "Missing since \(since.formatted(date: .omitted, time: .shortened))" }
        let parts = [pet.breed, pet.color].filter { !$0.isEmpty }
        return parts.isEmpty ? pet.kind.capitalized : parts.joined(separator: " · ")
    }
}

private struct ItemsTab: View {
    @Environment(AppModel.self) private var app
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void

    var body: some View {
        ForEach(app.items) { item in
            Button {
                if let spot = item.coordinate { focus(spot) }
                present(.item(item))
            } label: {
                HubRow(title: item.name, subtitle: itemLine(item)) {
                    GTIcon(name: "item-\(item.icon)", symbol: item.symbol, size: 22)
                        .foregroundStyle(Color.brand)
                        .frame(width: 43, height: 43)
                        .background(Color.brand.opacity(0.14), in: Circle())
                }
            }
            .buttonStyle(.plain)
        }
        HubAddRow(title: "Add an item", symbol: "key.fill") { present(.addItem) }
        Text("Keys, bags and bikes: use a GPS tracker or a Bluetooth key finder, or just mark where you left them.")
            .font(.rounded(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func itemLine(_ item: TrackedItem) -> String {
        guard let seen = item.seenAt else { return "No location yet" }
        var line = "Seen \(Format.ago(seen))"
        if let battery = item.batteryPct { line += " · \(Int(battery))% battery" }
        return line
    }
}

struct PlacesTab: View {
    @Environment(AppModel.self) private var app
    let suggestions: [PlaceSuggestion]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void
    @AppStorage("map.placeSuggestions") private var showSuggestions = true
    @State private var mutedNames = PlaceMute.muted

    var body: some View {
        if app.hasFamily {
            ForEach(app.places) { place in
                Button {
                    focus(place.coordinate)
                    present(.editPlace(place))
                } label: {
                    placeCard(title: place.name, subtitle: line(place)) {
                        PlaceMarkerView(place: place, size: 44)
                    }
                }
                .buttonStyle(PressableStyle())
                .overlay(alignment: .trailing) {
                    // Your own on/off for this place's arrive and leave notifications.
                    let off = mutedNames.contains(place.name.lowercased())
                    Button {
                        PlaceMute.set(place, muted: !off)
                        mutedNames = PlaceMute.muted
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: off ? "bell.slash.fill" : "bell.fill")
                            .font(.rounded(15, .semibold))
                            .foregroundStyle(off ? Color.secondary : Color.brand)
                            .frame(width: 40, height: 40)
                            .background((off ? Color.secondary : Color.brand).opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 34)
                    .accessibilityLabel(off ? "Turn on notifications for \(place.name)" : "Turn off notifications for \(place.name)")
                }
            }
            Button {
                let here = CLLocationManager().location?.coordinate
                present(.newPlace(Place(id: 0, name: "", latitude: here?.latitude ?? 0, longitude: here?.longitude ?? 0, radiusM: 152, notify: true)))
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.rounded(19, .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 52, height: 52)
                        .background(Color.brand.opacity(0.12), in: Circle())
                    Text("Add a place").font(.rounded(16, .semibold)).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.rounded(13, .semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
            }
            .buttonStyle(PressableStyle())
            Text("Tip: press and hold anywhere on the map to drop a pin and save it.")
                .font(.rounded(12).italic())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            if showSuggestions && !suggestions.isEmpty {
                Text("Suggested places")
                    .font(.rounded(18, .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                ForEach(suggestions) { suggestion in
                    Button {
                        focus(suggestion.coordinate)
                        present(.newPlace(Place(id: 0, name: "", latitude: suggestion.latitude, longitude: suggestion.longitude, radiusM: 152, notify: true)))
                    } label: {
                        placeCard(title: "A spot your family visits",
                                  subtitle: "\(suggestion.names.joined(separator: ", ")) · \(suggestion.days) days lately · Tap to save") {
                            Image(systemName: "star.fill")
                                .font(.rounded(18, .semibold))
                                .foregroundStyle(.yellow)
                                .frame(width: 52, height: 52)
                                .background(Color.brand.opacity(0.14), in: Circle())
                        }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("Save your first place", systemImage: "mappin.and.ellipse").font(.rounded(14, .bold))
                Text("Places send alerts when someone arrives or leaves. Tap + on the map to add one.")
                    .font(.rounded(12))
                    .foregroundStyle(.secondary)
            }
            .card()
        }
    }

    private func placeCard<Icon: View>(title: String, subtitle: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 14) {
            icon().frame(width: 72, height: 62)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.rounded(16, .semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.rounded(12)).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(.trailing, 46)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.rounded(13, .semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
    }

    private func line(_ place: Place) -> String {
        var parts = ["\(PlacesTab.across(place.radiusM)) across"]
        if mutedNames.contains(place.name.lowercased()) { parts.append("Muted for you") }
        else if !place.notify { parts.append("No alerts") } else if let schedule = place.scheduleText { parts.append(schedule) } else { parts.append("Arrive and leave alerts") }
        return parts.joined(separator: " · ")
    }

    /// Small circles read better in feet (or meters) than "0 mi".
    /// The fence's width, worded the same as in the place editor ("1,000 ft").
    static func across(_ radiusM: Int) -> String {
        if Units.miles {
            let feet = Double(radiusM) * 3.28084 * 2
            return feet >= 2_640 ? String(format: "%.1f mi", feet / 5_280) : "\(Int((feet / 250).rounded() * 250).formatted()) ft"
        }
        return radiusM * 2 >= 1_000 ? String(format: "%.1f km", Double(radiusM * 2) / 1_000) : "\(radiusM * 2) m"
    }

    static func size(_ meters: Int) -> String {
        if Format.usesMiles {
            let feet = Double(meters) * 3.28084
            if feet < 1000 { return "\(Int((feet / 25).rounded() * 25)) ft" }
            return String(format: "%.1f mi", feet / 5280)
        }
        return meters < 1000 ? "\(meters) m" : String(format: "%.1f km", Double(meters) / 1000)
    }
}

/// A pet's photo, or its animal symbol on a soft circle.
struct PetAvatar: View {
    let pet: Pet
    var size: CGFloat = 44
    @AppStorage(PetAvatar.versionKey) private var photoVersion = 0

    static let versionKey = "petPhoto.version"
    static func localPhoto(_ id: Int) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("pet-\(id).jpg")
    }

    var body: some View {
        Group {
            if pet.photoUrl == nil, let image = UIImage(contentsOfFile: Self.localPhoto(pet.id).path) {
                Image(uiImage: image).resizable().scaledToFill()
                    .id(photoVersion)
            } else {
                serverPhoto
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(pet.isLost ? Color.red : .white, lineWidth: pet.isLost ? 3 : 2))
    }

    private var serverPhoto: some View {
        ServerImage(path: pet.photoUrl) {
            ZStack {
                Circle().fill(Color.brand.opacity(0.85).gradient)
                GTIcon(name: "pet-\(pet.kind)", symbol: pet.symbol, size: size * 0.45, template: true)
                    .foregroundStyle(.white)
            }
        }
    }
}


/// One person in the list: their photo in a ring, what they're doing, where,
/// battery, and a status tag.
struct PersonListRow: View {
    let person: LivePerson
    var inTrouble = false

    private var live: Bool { Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow }
    private var driving: Bool { person.isDriving }

    var body: some View {
        HStack(spacing: 10) {
            // Just their round picture (a red ring only if they need help).
            PersonAvatar(driver: person.driver, size: 49, ring: .clear)
                .overlay(Circle().stroke(Color.red, lineWidth: inTrouble ? 3 : 0))
            VStack(alignment: .leading, spacing: 3) {
                Text(person.driver.name).font(.rounded(15, .bold)).lineLimit(1)
                HStack(spacing: 5) {
                    Image(systemName: driving ? "car.fill" : person.atPlace != nil ? "mappin" : "location.fill")
                        .font(.rounded(10, .bold))
                    Text(statusLine).font(.rounded(12, .semibold)).lineLimit(1)
                }
                .foregroundStyle(inTrouble ? Color.red : driving ? Color.brand : Color.brandDeep)
                Text(detailLine).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                if let battery = person.batteryPct {
                    HStack(spacing: 4) {
                        Image(systemName: BatterySymbol.name(battery, charging: person.charging == true))
                            .foregroundStyle(person.charging == true ? Color.green : battery < 20 ? Color.red : .secondary)
                        Text("\(Int(battery))%").font(.rounded(11, .semibold))
                    }
                }
                Text(tag)
                    .font(.rounded(10, .semibold))
                    .foregroundStyle(inTrouble ? Color.red : Color.brandDeep)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background((inTrouble ? Color.red : Color.brand).opacity(0.13), in: Capsule())
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(11)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        .contentShape(Rectangle())
    }

    private var ringColor: Color {
        if inTrouble { return .red }
        return Color(hex: person.driver.markerColor) ?? (driving ? Color.brand : Color.brandDeep)
    }

    private var statusLine: String {
        if inTrouble { return "Needs help" }
        if let note = person.privacyNote { return note }
        if driving {
            if let eta = DriveETA.shared.text(for: person.driver.userId) { return "Driving • \(eta)" }
            return "Driving • \(Format.speed(kmh: person.speedKmh ?? 0))"
        }
        if person.movement == .walking { return "Walking" }
        if person.movement == .moving { return "On the move" }
        if let place = person.atPlace { return "At \(place)" }
        return live ? "Here now" : "Last seen"
    }

    private var detailLine: String {
        if driving { return "Updated just now" }
        return "Updated \(Format.ago(person.timestamp))"
    }

    private var tag: String {
        if inTrouble { return "SOS" }
        if driving { return "Driving" }
        if person.movement == .walking { return "Walking" }
        return "Safe"
    }
}


/// Where the top of the panel's list is, to tell when it's scrolled to the top.
private struct PanelScrollTop: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}


/// Keeps track of whether the panel's list is scrolled all the way to the top.
private struct ScrollTopTracker: ViewModifier {
    @Binding var atTop: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 1
            } action: { _, top in
                atTop = top
            }
        } else {
            content
        }
    }
}
