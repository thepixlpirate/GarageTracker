import MapKit
import SwiftUI

/// Someone's card inside the map's pull-up panel (the map stays bright and
/// usable above it): where they are and for how long, their battery, today's
/// stops and drives, and their driving this week.
struct PersonPanelContent: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson
    /// Tells the map how long they've been where they are, for its bubble.
    var onSince: (Date?) -> Void = { _ in }

    @AppStorage(FeatureFlag.timeline.key) private var showTimeline = true
    @State private var address: String?
    @State private var day: HistoryDay?
    @State private var drives: [DayDrive] = []
    @State private var report: DrivingReport?
    @State private var showDriving = false
    @State private var loaded = false
    @State private var lookingAt: Place?
    @State private var savingHere: Place?
    @State private var showingHere = false
    @State private var iconTapAt = Date.distantPast
    @State private var placeAlertsVersion = 0
    @State private var lookVersion = 0
    /// Today, then earlier days as you scroll down.
    @State private var days: [TimelineDay] = []
    /// How far back has been looked at (a day is fetched once).
    @State private var oldestLooked = Date()
    @State private var loadingMore = false
    @State private var noMore = false
    @State private var headings: [Date: CGFloat] = [:]
    @State private var showCalendar = false
    @State private var driveDays: Set<DateComponents> = []
    @State private var jumpTo: Date?

    /// About how far back the server keeps a trail.
    private static let daysBack = 90

    private var isMe: Bool { person.driver.userId == app.profile?.userId }

    /// The stop they're at now, if they're still there.
    private var currentStop: HistoryDay.Stop? {
        guard let last = day?.stops.max(by: { $0.startedAt < $1.startedAt }),
              Date().timeIntervalSince(last.endedAt) < 15 * 60 else { return nil }
        return last
    }

    private var isDriving: Bool {
        person.isDriving
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusCard
            if canSaveHere { addLocationCard }
            if !isDriving, let place = savedPlaceHere { placeAlertsCard(place) }
            if !person.isPaused && showTimeline { todaySection }
            if let report, report.drives > 0 {
                Button { showDriving = true } label: { drivingCard(report) }
                    .buttonStyle(PressableStyle())
            }
        }
        .sheet(isPresented: $showDriving) {
            InsightsSheet(personId: person.driver.userId)
        }
        .task(id: person.driver.userId) {
            loaded = false
            address = person.isApproximate
                ? await PersonDetailView.area(for: person.coordinate)
                : await PersonDetailView.address(for: person.coordinate)
            if !person.isPaused {
                day = await app.historyDay(userId: person.driver.userId, date: Date())
                report = await app.drivingReport(userId: person.driver.userId)
                if let day { drives = DayDrive.split(day, summaries: report?.recent ?? []) }
                let today = Calendar.current.startOfDay(for: Date())
                days = [TimelineDay(date: today, stops: day?.stops ?? [], drives: drives)]
                oldestLooked = today
                noMore = false
            }
            onSince(currentStop?.startedAt)
            loaded = true
        }
        .onPreferenceChange(DayHeadingKey.self) { headings = $0 }
        .preference(key: StickyDayKey.self, value: stickyDay)
        .onReceive(NotificationCenter.default.publisher(for: .timelineCalendar)) { _ in openCalendar() }
        .sheet(isPresented: $showCalendar) {
            TimelineCalendarSheet(name: person.driver.firstName, selected: stickyDay ?? Date(),
                                  earliest: Date().addingTimeInterval(-Double(Self.daysBack) * 86_400),
                                  driveDays: driveDays) { day in
                Task { await jump(to: day) }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// The day heading that has scrolled up under the panel's top edge.
    private var stickyDay: Date? {
        headings.filter { $0.value <= 2 }.max { $0.value < $1.value }?.key
    }

    private func openCalendar() {
        showCalendar = true
        Task { driveDays = await app.driveDays(userId: person.driver.userId) }
    }

    /// Fetch earlier days until one has something in it (or the trail ends).
    /// With a target day, keep going until that day is loaded.
    private func loadMore(until target: Date? = nil) async {
        guard !loadingMore, !noMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        let cal = Calendar.current
        let limit = cal.date(byAdding: .day, value: -Self.daysBack, to: cal.startOfDay(for: Date())) ?? .distantPast
        let goal = target.map { cal.startOfDay(for: $0) }
        var tries = 0
        while goal != nil || tries < 14 {
            guard let next = cal.date(byAdding: .day, value: -1, to: oldestLooked), next >= limit else {
                noMore = true
                return
            }
            oldestLooked = next
            tries += 1
            let found = await app.historyDay(userId: person.driver.userId, date: next.addingTimeInterval(12 * 3600))
            let entry = TimelineDay(date: next, stops: found?.stops ?? [],
                                    drives: found.map { DayDrive.split($0, summaries: report?.recent ?? []) } ?? [])
            if !entry.isEmpty || next == goal { days.append(entry) }
            if let goal {
                if next <= goal { return }
            } else if !entry.isEmpty {
                return
            }
        }
        // Two weeks in a row with nothing: that's the end of what's kept.
        noMore = true
    }

    /// Picked in the calendar: load back to that day and scroll to it.
    private func jump(to picked: Date) async {
        let day = Calendar.current.startOfDay(for: picked)
        if day < oldestLooked { await loadMore(until: day) }
        NotificationCenter.default.post(name: .timelineExpand, object: nil)
        try? await Task.sleep(for: .milliseconds(350))
        jumpTo = days.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.date
            ?? days.last { $0.date >= day }?.date
    }

    // MARK: Where they are

    /// "Add this location": save where they are as a place.
    private var addLocationCard: some View {
        Button { saveHere() } label: {
            HStack(spacing: 12) {
                CardIcon(symbol: "mappin.and.ellipse")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add this location").font(.rounded(16, .semibold)).foregroundStyle(.primary)
                    Text("Save it as Home, Work, School or your own place").font(.rounded(13)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                CardPill(title: "Add")
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    /// Arrive and leave alerts for the place they're at, on or off for you.
    private func placeAlertsCard(_ place: Place) -> some View {
        Toggle(isOn: Binding(
            get: { _ = placeAlertsVersion; return !PlaceMute.isMuted(place) },
            set: { PlaceMute.set(place, muted: !$0); placeAlertsVersion += 1 }
        )) {
            HStack(spacing: 12) {
                CardIcon(symbol: "bell.badge")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Place alerts for \(place.name)").font(.rounded(16, .semibold))
                    Text("Get notified when people arrive or leave").font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
        }
        .tint(.green)
        .card()
    }

    /// Not driving, not at a saved place, and the exact spot is shared.
    private var canSaveHere: Bool {
        !isDriving && savedPlaceHere == nil && person.atPlace == nil && !person.isApproximate && !person.isPaused
    }

    /// Open the new-place screen right on this spot (it fills in the address).
    private func saveHere() {
        savingHere = Place(id: 0, name: "", latitude: person.latitude, longitude: person.longitude, radiusM: 76, notify: true)
    }

    private var statusCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(headline).font(.rounded(20, .bold)).lineLimit(2)
                }
                if let since = currentStop?.startedAt, !isDriving {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text("Since \(since.formatted(date: .omitted, time: .shortened)) • \(PersonMarker.length(from: since, to: context.date)) here")
                            .font(.rounded(14)).foregroundStyle(.secondary)
                    }
                }
                if let address {
                    Text(person.isApproximate ? "Near \(address)" : address)
                        .font(.rounded(13)).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(Date().timeIntervalSince(person.timestamp) < 60 ? "Updated just now" : "Updated \(Format.ago(person.timestamp))")
                    .font(.rounded(11)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if !isDriving, let place = savedPlaceHere {
                // Tap to change how this place looks.
                // Only a real tap opens it: swiping over it scrolls the page.
                PlaceMarkerView(place: place, size: 72, version: lookVersion, personId: person.driver.userId)
                    .frame(width: 84, height: 78)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.rounded(9, .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.brand, in: Circle())
                    }
                    .contentShape(Rectangle())
                    .deliberateTap { iconTapAt = Date(); lookingAt = place }
                    .accessibilityLabel("Change how \(place.name) looks")
            } else if !isDriving, let name = person.atPlace, !person.isApproximate {
                // They're at a place this phone's list doesn't have: save it
                // here, then pick its picture.
                GTIcon(name: placeIconName, symbol: placeSymbol, size: 28)
                    .foregroundStyle(Color.brand)
                    .frame(width: 59, height: 59)
                    .background(Color.brand.opacity(0.12), in: Circle())
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.rounded(9, .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.brand, in: Circle())
                            .offset(x: 2, y: 2)
                    }
                    .contentShape(Rectangle())
                    .deliberateTap {
                        iconTapAt = Date()
                        savingHere = Place(id: 0, name: name, latitude: person.latitude, longitude: person.longitude, radiusM: 152, notify: true)
                    }
                    .accessibilityLabel("Save \(name) and choose its picture")
            } else {
                GTIcon(name: placeIconName, symbol: placeSymbol, size: 28)
                    .foregroundStyle(Color.brand)
                    .frame(width: 59, height: 59)
                    .background(Color.brand.opacity(0.12), in: Circle())
            }
        }
        .card()
        .contentShape(Rectangle())
        // A tap (not a scroll) opens the location page; the picture has its own button.
        .deliberateTap {
            // Not when the tap was on the picture (that opens its own screen).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if !isDriving && Date().timeIntervalSince(iconTapAt) > 0.4 { showingHere = true }
            }
        }
        .sheet(isPresented: $showingHere) {
            let stop = currentStop ?? HistoryDay.Stop(latitude: person.latitude, longitude: person.longitude,
                                                      startedAt: person.timestamp, endedAt: Date(), placeName: person.atPlace)
            StopDetailSheet(stop: stop, isNow: true, who: person.driver.firstName,
                            name: stop.placeName ?? address ?? "this spot",
                            length: PersonMarker.length(from: stop.startedAt, to: Date()),
                            times: "Since \(stop.startedAt.formatted(date: .omitted, time: .shortened))",
                            place: savedPlaceHere, personId: person.driver.userId) {
                showingHere = false
                saveHere()
            }
            .presentationDetents([.large])
        }
        .contextMenu {
            if canSaveHere {
                Button { saveHere() } label: { Label("Save this spot as a place", systemImage: "mappin.and.ellipse") }
            }
        }
        .sheet(item: $savingHere) { place in PlaceEditView(place: place, isNew: true) }
        .sheet(item: $lookingAt) { place in
            PlaceLookPicker(place: place, personId: person.driver.userId, personName: person.driver.firstName) { lookVersion += 1 }
        }
    }

    /// The saved place they're at, if any.
    /// The saved place they're at: by name, or else the place whose circle
    /// they're inside.
    private var savedPlaceHere: Place? {
        app.savedPlace(for: person, named: person.atPlace ?? currentStop?.placeName)
    }

    private var headline: String {
        if let note = person.privacyNote { return note }
        if person.movement == .walking { return "Walking · \(Format.speed(kmh: person.speedKmh ?? 0))" }
        if person.movement == .moving { return "On the move · \(Format.speed(kmh: person.speedKmh ?? 0))" }
        if isDriving {
            let eta = DriveETA.shared.text(for: person.driver.userId).map { " · \($0)" } ?? ""
            return "Driving · \(Format.speed(kmh: person.speedKmh ?? 0))\(eta)"
        }
        if let place = person.atPlace { return "At \(place)" }
        if let name = currentStop?.placeName { return "At \(name)" }
        return Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow ? "Here now" : "Last seen \(Format.ago(person.timestamp))"
    }

    private var placeIconName: String {
        if isDriving { return "place-driving" }
        let name = (person.atPlace ?? "").lowercased()
        if name.contains("home") { return "place-home" }
        if name.contains("work") { return "place-work" }
        if name.contains("school") { return "place-school" }
        return "place-other"
    }

    private var placeSymbol: String {
        switch placeIconName {
        case "place-driving": return "car.fill"
        case "place-home": return "house.fill"
        case "place-work": return "briefcase.fill"
        case "place-school": return "graduationcap.fill"
        default: return "mappin.circle.fill"
        }
    }

    // MARK: Today

    /// Stops and drives in time order, newest first.
    private enum Item: Identifiable {
        case stop(HistoryDay.Stop)
        case drive(DayDrive)
        var id: Date {
            switch self {
            case let .stop(s): return s.startedAt
            case let .drive(d): return d.start.addingTimeInterval(0.5)
            }
        }
        var time: Date { id }
    }


    private var todaySection: some View {
        ScrollViewReader { proxy in
            // Not lazy: every day's heading has to keep reporting where it is.
            VStack(alignment: .leading, spacing: 12) {
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
                ForEach(days) { entry in
                    daySection(entry)
                }
                if loaded && !noMore {
                    ProgressView()
                        .frame(maxWidth: .infinity).padding()
                        .onAppear { Task { await loadMore() } }
                } else if loaded && days.count > 1 {
                    Text("That's as far back as \(person.driver.firstName)'s history goes.")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
            }
            .onChange(of: jumpTo) { _, day in
                guard let day else { return }
                withAnimation(.snappy) { proxy.scrollTo(day, anchor: .top) }
                jumpTo = nil
            }
        }
    }

    private func daySection(_ entry: TimelineDay) -> some View {
        let entries = entryItems(entry)
        let isToday = Calendar.current.isDateInToday(entry.date)
        return VStack(alignment: .leading, spacing: 12) {
            DayPill(date: entry.date, trailing: entry.drives.isEmpty ? nil
                    : "\(entry.drives.count) \(entry.drives.count == 1 ? "trip" : "trips") • \(Format.distance(km: entry.drives.reduce(0) { $0 + $1.distanceKm }))") {
                openCalendar()
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: DayHeadingKey.self, value: [entry.date: g.frame(in: .named("panelScroll")).minY])
            })
            .padding(.top, 4)
            if entries.isEmpty {
                Text(isToday ? "Nothing yet today." : "Nothing this day.")
                    .font(.rounded(12)).foregroundStyle(.secondary).card()
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, item in
                TimelineEntry(last: index == entries.count - 1, label: timelineLabel(item)) {
                    switch item {
                    case let .drive(drive): TimelineDriveCard(drive: drive, driver: person.driver)
                    case let .stop(stop): StopCard(stop: stop, isNow: isToday && stop.id == currentStop?.id, who: person.driver.firstName, personId: person.driver.userId)
                    }
                }
            }
        }
        .id(entry.date)
    }

    private func entryItems(_ entry: TimelineDay) -> [Item] {
        (entry.stops.map(Item.stop) + entry.drives.map(Item.drive)).sorted { $0.time > $1.time }
    }

    private func timelineLabel(_ item: Item) -> String {
        switch item {
        case .stop: return "Arrived / stop"
        case let .drive(d): return "Drive • \(d.minutes) min"
        }
    }

    private func drivingCard(_ report: DrivingReport) -> some View {
        HStack(spacing: 10) {
            if let score = report.score { ScoreRing(score: score, size: 43) }
            VStack(alignment: .leading, spacing: 3) {
                Text("Driving this week").font(.rounded(15, .bold))
                Text("\(report.drives) drives · \(Format.distance(km: report.distanceKm)) · top \(Format.speed(kmh: report.maxSpeedKmh))")
                    .font(.rounded(11)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .card()
    }
}

/// A place they stayed, like Life360's: "At Dollar Tree", the times, a
/// street-view photo, how long, and Save place. Tap it for the details.
struct StopCard: View {
    @Environment(AppModel.self) private var app
    let stop: HistoryDay.Stop
    let isNow: Bool
    var who: String = ""
    var personId: Int? = nil
    @State private var name: String?
    @State private var scene: MKLookAroundScene?
    @State private var saving: Place?
    @State private var showDetail = false

    private var length: String {
        let minutes = max(1, Int((isNow ? Date() : stop.endedAt).timeIntervalSince(stop.startedAt) / 60))
        return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    }

    private var savedPlace: Place? {
        guard let placeName = stop.placeName else { return nil }
        return app.places.first { $0.name == placeName }
    }

    private var times: String {
        isNow ? "Since \(stop.startedAt.formatted(date: .omitted, time: .shortened))"
            : "\(stop.startedAt.formatted(date: .omitted, time: .shortened)) – \(stop.endedAt.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("At \(stop.placeName ?? name ?? "…")").font(.sentient(18, .bold)).lineLimit(2)
                    Text(times).font(.rounded(12)).foregroundStyle(.secondary)
                }
                Spacer()
                thumbnail
            }
            HStack {
                Label(length, systemImage: "clock")
                    .font(.rounded(12, .bold))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.chip, in: Capsule())
                Spacer()
                if stop.placeName == nil {
                    Button {
                        saving = Place(id: 0, name: name ?? "", latitude: stop.latitude, longitude: stop.longitude, radiusM: 150, notify: true)
                    } label: {
                        HStack(spacing: 8) {
                            Text("Save place")
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(.white)
                                .frame(width: 25, height: 25)
                                .background(Color.brand, in: Circle())
                        }
                        .font(.rounded(12, .bold))
                        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 4)
                        .background(Color.brand.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture { showDetail = true }
        .task {
            if stop.placeName == nil { name = await PlaceNamer.name(for: stop.coordinate) }
            scene = try? await MKLookAroundSceneRequest(coordinate: stop.coordinate).scene
        }
        .sheet(item: $saving) { place in PlaceEditView(place: place, isNew: true) }
        .sheet(isPresented: $showDetail) {
            StopDetailSheet(stop: stop, isNow: isNow, who: who, name: stop.placeName ?? name ?? "this spot", length: length, times: times, place: savedPlace, personId: personId) {
                showDetail = false
                saving = Place(id: 0, name: name ?? "", latitude: stop.latitude, longitude: stop.longitude, radiusM: 150, notify: true)
            }
            .presentationDetents([.large])
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if let saved = savedPlace {
            PlaceMarkerView(place: saved, size: 46, personId: personId)
                .frame(width: 75, height: 75)
                .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let scene {
            StreetViewThumb(scene: scene, tapToOpen: false)
                .frame(width: 85, height: 75)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .allowsHitTesting(false)
        } else {
            Image(systemName: "mappin.circle.fill")
                .font(.rounded(28)).foregroundStyle(Color.brand)
                .frame(width: 75, height: 75)
                .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// "Jess's location": the spot on a map with its circle, the nearest place,
/// the address, the times, how long they stayed, and Save place.
struct StopDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let stop: HistoryDay.Stop
    let isNow: Bool
    let who: String
    let name: String
    let length: String
    let times: String
    /// The saved place they were at, if any (its look can be changed here).
    var place: Place? = nil
    var personId: Int? = nil
    var save: () -> Void
    @State private var address: String?
    @State private var editingLook = false
    @State private var lookVersion = 0
    @State private var streetView: MKLookAroundScene?
    @State private var mapSettings = false
    @AppStorage("map.look") private var look = MapLook.standard.rawValue
    @AppStorage("map.businesses") private var businesses = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(initialPosition: .region(MKCoordinateRegion(center: stop.coordinate, latitudinalMeters: 700, longitudinalMeters: 700))) {
                MapCircle(center: stop.coordinate, radius: 150)
                    .foregroundStyle(Color.brand.opacity(0.18))
                    .stroke(Color.brand, lineWidth: 2)
                Annotation("", coordinate: stop.coordinate) {
                    if let place {
                        PlaceMarkerView(place: place, size: 40, version: lookVersion, personId: personId)
                    } else {
                    Image(systemName: "mappin")
                        .font(.rounded(16, .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.brand, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                        .shadow(radius: 4)
                    }
                }
            }
            .mapStyle((MapLook(rawValue: look) ?? .standard).style(details: businesses)).mapAppearance()
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
            // Street view (where there is one) on the left and the map type
            // button on the right, just above the card.
            HStack(alignment: .bottom) {
                if let streetView {
                    StreetViewThumb(scene: streetView)
                        .frame(width: 108, height: 75)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                }
                Spacer()
                Button { mapSettings = true } label: {
                    Image(systemName: "square.3.layers.3d").font(.rounded(17, .semibold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 44, height: 44).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Map type and details")
            }
            .padding(.horizontal, 14)
            VStack(alignment: .leading, spacing: 10) {
                Text(who.isEmpty ? "Their location" : "\(who)'s location").font(.sentient(23, .bold))
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stop.placeName.map { "At \($0)" } ?? "Near \(name)").font(.rounded(15, .bold))
                        if let address { Text(address).font(.rounded(13)) }
                        Text(times).font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    lookButton
                }
                Text("How long").font(.rounded(14, .bold)).padding(.top, 6)
                Label(length, systemImage: "clock")
                    .font(.rounded(12, .bold))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.chip, in: Capsule())
                if stop.placeName == nil {
                    Button {
                        save()
                    } label: {
                        Label("Save place", systemImage: "mappin.and.ellipse")
                    }
                    .buttonStyle(.pill(.brand))
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Color.hubBackground, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .padding(10)
            }
        }
        .sheet(isPresented: $mapSettings) {
            MapTypeSheet(center: stop.coordinate).presentationDetents([.medium, .large])
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.rounded(14, .bold))
                    .frame(width: 38, height: 38).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(13)
        }
        .fontDesign(.rounded)
        .task {
            address = await SafetyCenter.addressLine(for: CLLocation(latitude: stop.latitude, longitude: stop.longitude))
        }
        .task {
            streetView = try? await MKLookAroundSceneRequest(coordinate: stop.coordinate).scene
        }
        .sheet(isPresented: $editingLook) {
            if let place { PlaceLookPicker(place: place, personId: personId, personName: who.isEmpty ? nil : who) { lookVersion += 1 } }
        }
    }

    /// The place's icon, with a pencil to change its icon or picture.
    /// A spot that isn't saved yet gets saved first.
    private var lookButton: some View {
        Button {
            if place != nil { editingLook = true } else { save() }
        } label: {
            Group {
                if let place {
                    PlaceMarkerView(place: place, size: 62, version: lookVersion, personId: personId)
                } else {
                    Image(systemName: "mappin")
                        .font(.rounded(24, .bold))
                        .foregroundStyle(.white)
                        .frame(width: 62, height: 62)
                        .background(Color.brand.gradient, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                }
            }
            .frame(width: 80, height: 80)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "pencil")
                    .font(.rounded(11, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.brand, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(place == nil ? "Save this spot to pick its icon" : "Change this place's icon or picture")
    }
}

/// The buttons under the name on someone's card: directions
/// (with how long it'd take), ring their phone, and a place alert.
struct PersonActionBar: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson
    @State private var eta: TimeInterval?
    @State private var ringing = false
    @State private var showRing = false
    @State private var showPlaceChoice = false
    @State private var newPlace: Place?
    @State private var rule: ArrivalRule?
    @State private var members: [FamilyMember] = []

    private var isMe: Bool { person.driver.userId == app.profile?.userId }

    var body: some View {
        HStack(spacing: 8) {
            if !person.isPaused && !isMe {
                DirectionsButton(spot: person.coordinate, name: person.driver.name) {
                    chip(eta.map { "\(max(1, Int($0 / 60))) min" } ?? "Directions", "arrow.triangle.turn.up.right.diamond")
                }
            }
            if !isMe && app.hasFamily {
                Button {
                    showRing = true
                } label: { chip(ringing ? "Ringing" : "Ring phone", ringing ? "bell.and.waves.left.and.right.fill" : "bell") }
                Button {
                    showPlaceChoice = true
                } label: { chip("Place alert", "mappin.and.ellipse") }
            }
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 10)
        .sheet(item: $rule) { rule in
            NavigationStack { ArrivalRuleEditView(rule: rule, isNew: true, members: members) }
        }
        .sheet(isPresented: $showRing) {
            RingSheet(person: person, ringing: $ringing)
                .presentationDetents([.height(430)])
                .presentationCornerRadius(32)
        }
        .sheet(isPresented: $showPlaceChoice) {
            PlaceAlertChoiceSheet(person: person) { choice in
                showPlaceChoice = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    switch choice {
                    case .newPlace:
                        newPlace = Place(id: 0, name: "", latitude: person.latitude, longitude: person.longitude, radiusM: 152, notify: true)
                    case .arrival, .curfew:
                        members = (try? await app.members()) ?? []
                        let place = app.places.first
                        rule = ArrivalRule(id: 0, userId: person.driver.userId, placeId: place?.id ?? 0,
                                           kind: choice == .curfew ? "be_at" : "arrive_by",
                                           days: "1111100", minute: choice == .curfew ? 22 * 60 : 8 * 60, enabled: true,
                                           personName: person.driver.name, placeName: place?.name ?? "")
                    }
                }
            }
            .presentationDetents([.height(470)])
            .presentationCornerRadius(32)
        }
        .sheet(item: $newPlace) { place in PlaceEditView(place: place, isNew: true) }
        .task(id: person.driver.userId) {
            guard !isMe, !person.isPaused, let here = CLLocationManager().location?.coordinate else { return }
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: here))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
            request.transportType = .automobile
            eta = try? await MKDirections(request: request).calculateETA().expectedTravelTime
        }
    }

    private func chip(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.rounded(14, .semibold))
            Text(title).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(Color.card, in: Capsule())
        .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
    }
}


/// A step on the day's timeline: a dot and a label on a line down the left.
struct TimelineEntry<Content: View>: View {
    var last = false
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().fill(Color.brandDeep).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color.hubBackground, lineWidth: 2))
                    .padding(.top, 5)
                if !last {
                    Rectangle().fill(Color.secondary.opacity(0.3)).frame(width: 2)
                }
            }
            .frame(width: 14)
            VStack(alignment: .leading, spacing: 8) {
                Text(label).font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                content()
            }
            .padding(.bottom, 8)
        }
    }
}

/// A drive on the timeline: from and to, times, average and top speed,
/// score, its route with a replay button, and how focused it was.
struct TimelineDriveCard: View {
    let drive: DayDrive
    let driver: Driver
    @State private var playing = false
    @State private var from: String?
    @State private var to: String?

    var body: some View {
        let s = drive.summary ?? drive.estimatedSummary
        let score = drive.summary?.score ?? InsightTotals.score(hardBrakes: s.hardBrakes, rapidAccels: s.rapidAccels, speedingSeconds: s.speedingSeconds, phoneSeconds: s.phoneSeconds)
        let hours = max(drive.end.timeIntervalSince(drive.start) / 3600, 1.0 / 60)
        VStack(alignment: .leading, spacing: 10) {
            Text("Drive: \(from ?? "…") to \(to ?? "…")").font(.rounded(15, .bold)).lineLimit(2)
            Text("\(drive.start.formatted(date: .omitted, time: .shortened)) – \(drive.end.formatted(date: .omitted, time: .shortened)) • \(Format.distance(km: drive.distanceKm))")
                .font(.rounded(12)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                pill("Avg: \(Format.speed(kmh: drive.distanceKm / hours))")
                pill("Top: \(Format.speed(kmh: max(s.maxSpeedKmh, drive.topSpeedKmh ?? 0)))")
                HStack(spacing: 4) {
                    Text("Score: \(score)")
                    Text(score >= 90 ? "Great" : score >= 80 ? "Good" : score >= 70 ? "Fair" : "Low")
                        .foregroundStyle(score >= 70 ? Color.brand : Color.red).bold()
                }
                .font(.rounded(11, .medium))
                .padding(.horizontal, 9).frame(height: 23)
                .background(Color.chip, in: Capsule())
            }
            Button { playing = true } label: {
                InsightRouteMap(coordinates: drive.coordinates)
                    .frame(height: 123)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        Label("Play route replay", systemImage: "play.fill")
                            .font(.rounded(11, .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(Color.card, in: Capsule())
                            .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
                            .padding(10)
                    }
            }
            .buttonStyle(.plain)
            Label(focusLine(s), systemImage: "checkmark.circle.fill")
                .font(.rounded(11, .medium))
                .foregroundStyle(s.phoneSeconds == 0 && s.hardBrakes == 0 ? Color.brandDeep : .secondary)
                .padding(.horizontal, 10).frame(height: 23)
                .background(Color.chip, in: Capsule())
        }
        .padding(11)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        .fullScreenCover(isPresented: $playing) { DrivePlaybackView(drive: drive, driver: driver) }
        .task(id: drive.id) {
            from = drive.fromPlace
            to = drive.toPlace
            if from == nil { from = await PlaceNamer.name(for: drive.from) }
            if to == nil { to = await PlaceNamer.name(for: drive.to) }
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.rounded(11, .medium))
            .padding(.horizontal, 9).frame(height: 23)
            .background(Color.chip, in: Capsule())
    }

    private func focusLine(_ s: DriveSummary) -> String {
        let total = max(1, drive.end.timeIntervalSince(drive.start))
        let focus = max(0, min(100, Int(((1 - Double(s.phoneSeconds) / total) * 100).rounded())))
        let braking = s.hardBrakes == 0 ? "No sudden braking" : "\(s.hardBrakes) sudden \(s.hardBrakes == 1 ? "stop" : "stops")"
        return "\(focus)% focused • \(braking)"
    }
}


/// "Ring phone": says what will happen, rings, and lets you stop it.
struct RingSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let person: LivePerson
    @Binding var ringing: Bool
    @State private var ringId: Int?
    @State private var started: Date?
    @State private var problem: String?
    @State private var working = false
    /// They stopped it from their phone.
    @State private var stoppedByThem = false
    private static let seconds = 30

    private var first: String { person.driver.firstName }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                if ringing {
                    ForEach(0..<3) { i in
                        Circle()
                            .stroke(Color.brand.opacity(0.35), lineWidth: 2)
                            .frame(width: 96, height: 96)
                            .phaseAnimator([false, true]) { view, on in
                                view.scaleEffect(on ? 1.9 : 1).opacity(on ? 0 : 1)
                            } animation: { _ in .easeOut(duration: 1.6).delay(Double(i) * 0.5) }
                    }
                }
                Image(systemName: ringing ? "bell.and.waves.left.and.right.fill" : "bell.fill")
                    .font(.rounded(38, .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, options: .repeating, isActive: ringing)
                    .frame(width: 96, height: 96)
                    .background(Color.brand.gradient, in: Circle())
            }
            .frame(height: 140)
            if stoppedByThem {
                Label("\(first) stopped the ringing", systemImage: "checkmark.circle.fill")
                    .font(.rounded(22, .bold)).foregroundStyle(Color.brand)
                Text("They found their phone.").font(.rounded(14)).foregroundStyle(.secondary)
                Button("Done") { dismiss() }
                    .buttonStyle(.pill(.brand))
            } else if ringing {
                Text("Ringing \(first)'s phone").font(.rounded(24, .bold))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Self.seconds - Int(context.date.timeIntervalSince(started ?? .now)))
                    Text(left > 0 ? "It plays a loud sound for \(left) more seconds, even if it's on silent. \(first) can stop it from their phone." : "Done ringing. Ring again if you still can't find it.")
                        .font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .onChange(of: left) { _, now in if now == 0 { ringing = false } }
                }
                Button {
                    stop()
                } label: {
                    Label("Stop ringing", systemImage: "stop.fill")
                }
                .buttonStyle(.pill(.danger))
            } else {
                Text("Ring \(first)'s phone?").font(.rounded(24, .bold))
                Text("\(first)'s phone plays a loud sound for \(Self.seconds) seconds, even if it's on silent, so it's easy to find. They'll see that you rang it.")
                    .font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let problem {
                    Text(problem).font(.rounded(13, .semibold)).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                Button {
                    ring()
                } label: {
                    if working { ProgressView().tint(.white) } else { Label("Ring now", systemImage: "bell.fill") }
                }
                .buttonStyle(.pill(.brand))
                .disabled(working)
                Button("Cancel") { dismiss() }
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(Color.navy)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .animation(.snappy, value: ringing)
        .animation(.snappy, value: stoppedByThem)
        // While it rings, check every few seconds whether they stopped it.
        .task(id: ringing) {
            guard ringing else { return }
            while ringing && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard ringing else { return }
                if await app.ringStopped(ringId) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    stoppedByThem = true
                    ringing = false
                    return
                }
            }
        }
    }

    private func ring() {
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                stoppedByThem = false
                ringId = try await app.ring(person.driver.userId)
                started = .now
                ringing = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                problem = errorText(error)
            }
        }
    }

    private func stop() {
        ringing = false
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            await app.stopRing(ringId)
            dismiss()
        }
    }
}

/// "Place alert": save where they are as a place (the usual), or set an
/// arrival alert or curfew.
struct PlaceAlertChoiceSheet: View {
    enum Choice { case newPlace, arrival, curfew }
    let person: LivePerson
    var pick: (Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Place alerts for \(person.driver.firstName)").font(.rounded(24, .bold))
            Text("Get told when \(person.driver.firstName) comes and goes, or if they're not where they should be.")
                .font(.rounded(14)).foregroundStyle(.secondary)
                .padding(.bottom, 4)
            option("mappin.circle.fill", "Save this spot as a place",
                   "Name where \(person.driver.firstName) is now and get arrive and leave alerts.", main: true) { pick(.newPlace) }
            option("clock.badge.checkmark.fill", "Arrival alert",
                   "Know if they haven't reached a place by a certain time.") { pick(.arrival) }
            option("moon.stars.fill", "Curfew",
                   "Know if they're not at a place, like home, by a set time at night.") { pick(.curfew) }
        }
        .padding(22)
    }

    private func option(_ symbol: String, _ title: String, _ text: String, main: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.rounded(20, .semibold))
                    .foregroundStyle(main ? .white : Color.brand)
                    .frame(width: 46, height: 46)
                    .background(main ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(Color.brand.opacity(0.12)),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(16, .bold)).foregroundStyle(.primary)
                    Text(text).font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.rounded(12, .semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(main ? Color.brand.opacity(0.4) : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}


extension AppModel {
    /// The saved place someone is at: by name, or else the place whose circle
    /// they're inside.
    func savedPlace(for person: LivePerson, named name: String? = nil) -> Place? {
        if let name = name ?? person.atPlace,
           let match = places.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return match
        }
        let here = CLLocation(latitude: person.latitude, longitude: person.longitude)
        return places
            .map { ($0, CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here)) }
            .filter { $0.1 <= Double(max($0.0.radiusM, 100)) }
            .min { $0.1 < $1.1 }?.0
    }
}


/// A still street view picture with no badges on it. Tapping it opens the
/// full street view (Apple shows its own credit there).
struct StreetViewThumb: View {
    let scene: MKLookAroundScene
    var tapToOpen = true
    @State private var image: UIImage?
    @State private var open = false

    var body: some View {
        GeometryReader { geo in
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color.gray.opacity(0.25)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .task(id: geo.size) {
                guard geo.size.width > 0 else { return }
                let options = MKLookAroundSnapshotter.Options()
                options.size = CGSize(width: geo.size.width * 2, height: geo.size.height * 2)
                options.pointOfInterestFilter = .excludingAll
                if let shot = try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot {
                    image = shot.image
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if tapToOpen { open = true } }
        .lookAroundViewer(isPresented: $open, initialScene: scene)
        .accessibilityLabel("Street view")
        .accessibilityAddTraits(tapToOpen ? .isButton : [])
    }
}
