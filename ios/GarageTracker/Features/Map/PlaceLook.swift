import MapKit
import PhotosUI
import SwiftUI

/// How a saved place looks on the map: an icon on a color, your own photo,
/// or a picture you added to the app (images named "placeart-..." in
/// Assets). Kept on this phone.
enum PlaceLook {
    struct Option: Identifiable, Hashable {
        let id: String
        let symbol: String
        let color: Color
    }

    struct Group: Identifiable {
        let id: String
        let symbol: String
        let options: [Option]
    }

    private static func c(_ swatch: String) -> Color { CardPalette.swatches.first { $0.id == swatch }?.top ?? .blue }

    static let groups: [Group] = [
        Group(id: "Homes", symbol: "house", options: [
            Option(id: "home-blue", symbol: "house.fill", color: c("ocean")),
            Option(id: "home-red", symbol: "house.fill", color: c("cherry")),
            Option(id: "home-green", symbol: "house.fill", color: c("forest")),
            Option(id: "lodge", symbol: "house.lodge.fill", color: c("copper")),
            Option(id: "apartment", symbol: "building.fill", color: c("slate")),
            Option(id: "condo", symbol: "building.2.fill", color: c("grape")),
            Option(id: "cabin", symbol: "tent.fill", color: c("olive")),
            Option(id: "family", symbol: "figure.2.and.child.holdinghands", color: c("coral")),
        ]),
        Group(id: "Work and school", symbol: "briefcase", options: [
            Option(id: "work", symbol: "briefcase.fill", color: c("navy")),
            Option(id: "office", symbol: "building.columns.fill", color: c("graphite")),
            Option(id: "school", symbol: "graduationcap.fill", color: c("amber")),
            Option(id: "library", symbol: "books.vertical.fill", color: c("chocolate")),
            Option(id: "shop-work", symbol: "hammer.fill", color: c("flame")),
            Option(id: "hospital", symbol: "cross.case.fill", color: c("cherry")),
        ]),
        Group(id: "Shops and food", symbol: "storefront", options: [
            Option(id: "groceries", symbol: "cart.fill", color: c("mint")),
            Option(id: "shopping", symbol: "bag.fill", color: c("rose")),
            Option(id: "restaurant", symbol: "fork.knife", color: c("sunset")),
            Option(id: "coffee", symbol: "cup.and.saucer.fill", color: c("chocolate")),
            Option(id: "gas", symbol: "fuelpump.fill", color: c("sky")),
            Option(id: "garage", symbol: "wrench.and.screwdriver.fill", color: c("slate")),
        ]),
        Group(id: "Outdoors", symbol: "tree", options: [
            Option(id: "park", symbol: "tree.fill", color: c("forest")),
            Option(id: "nature", symbol: "leaf.fill", color: c("lime")),
            Option(id: "mountains", symbol: "mountain.2.fill", color: c("teal")),
            Option(id: "beach", symbol: "beach.umbrella.fill", color: c("lagoon")),
            Option(id: "sports", symbol: "sportscourt.fill", color: c("amber")),
            Option(id: "running", symbol: "figure.run", color: c("violet")),
        ]),
        Group(id: "Other", symbol: "mappin.and.ellipse", options: [
            Option(id: "gym", symbol: "dumbbell.fill", color: c("graphite")),
            Option(id: "friends", symbol: "heart.fill", color: c("bubblegum")),
            Option(id: "favorite", symbol: "star.fill", color: c("sunshine")),
            Option(id: "airport", symbol: "airplane", color: c("sky")),
            Option(id: "vet", symbol: "pawprint.fill", color: c("peach")),
            Option(id: "pin", symbol: "mappin", color: c("ocean")),
        ]),
    ]

    static var allOptions: [Option] { groups.flatMap(\.options) }

    /// 3D miniatures, in sections. Ids are the asset names.
    struct Model: Identifiable, Hashable {
        let id: String
        let label: String
    }
    private static let threeDSets: [(title: String, slug: String, count: Int)] = [
        ("Homes", "home", 48), ("Work", "work", 25), ("School", "school", 12),
        ("Places", "places", 27), ("Unusual", "fun", 29), ("Markers", "marker", 9),
    ]
    /// Pictures taken out (cut off badly).
    private static let removed: Set<String> = ["placeart-3d-home-09"]
    static let threeD: [(section: String, models: [Model])] = threeDSets.map { title, slug, count in
        (title, (1...count).map { n in
            Model(id: String(format: "placeart-3d-%@-%02d", slug, n), label: "\(title) picture \(n)")
        }.filter { !removed.contains($0.id) })
    }
    static func model(_ id: String) -> Model? { threeD.flatMap(\.models).first { $0.id == id } }

    /// Pictures you added to the app (Assets: placeart-house1 ...).
    static let artNames: [String] = (1...24).flatMap { n in ["placeart-\(n)", "placeart-house\(n)"] }
        .filter { UIImage(named: $0) != nil }

    /// Looks are kept on this phone only. A place has one look, the same on
    /// every card, in Places and in its editor, wherever it was picked.
    static func key(_ placeId: Int, person: Int? = nil) -> String {
        "placeLook.\(placeId)"
    }

    /// Once at launch: older versions kept a look per person; make one the
    /// place's own look so it shows everywhere.
    static func migrate() {
        let ids = Set(UserDefaults.standard.dictionaryRepresentation().keys.compactMap { key -> Int? in
            let parts = key.split(separator: ".")
            guard parts.count == 3, parts[0] == "placeLook", parts[2].hasPrefix("p") else { return nil }
            return Int(parts[1])
        })
        for id in ids where UserDefaults.standard.string(forKey: "placeLook.\(id)") == nil { _ = adoptOld(id) }
        for id in ids {
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("placeLook.\(id).p") {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    private static func adoptOld(_ placeId: Int) -> String? {
        let defaults = UserDefaults.standard
        let prefix = "placeLook.\(placeId).p"
        guard let oldKey = defaults.dictionaryRepresentation().keys.sorted().first(where: { $0.hasPrefix(prefix) }),
              let look = defaults.string(forKey: oldKey) else { return nil }
        defaults.set(look, forKey: "placeLook.\(placeId)")
        if look == "photo", let person = Int(oldKey.dropFirst(prefix.count)) {
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let old = folder.appendingPathComponent("place-\(placeId)-p\(person).jpg")
            if FileManager.default.fileExists(atPath: old.path) {
                try? FileManager.default.removeItem(at: photoFile(placeId))
                try? FileManager.default.moveItem(at: old, to: photoFile(placeId))
            }
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) { defaults.removeObject(forKey: key) }
        return look
    }
    /// Bumped on every change, so every marker of a place redraws right away.
    static let versionKey = "placeLook.version"

    static func photoFile(_ placeId: Int, person: Int? = nil) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("place-\(placeId).jpg")
    }

    /// Which look to use: this person's own pick for the place, else the place's.
    static func owner(_ place: Place, person: Int?) -> Int? { nil }

    /// A new place's look was picked before it had an id: give it to the saved place.
    static func move(from oldId: Int, to newId: Int) {
        let defaults = UserDefaults.standard
        guard oldId != newId, let look = defaults.string(forKey: key(oldId)) else { return }
        defaults.set(look, forKey: key(newId))
        defaults.removeObject(forKey: key(oldId))
        try? FileManager.default.removeItem(at: photoFile(newId))
        try? FileManager.default.moveItem(at: photoFile(oldId), to: photoFile(newId))
        defaults.set(defaults.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    /// A picked 3D model or photo (not just an icon).
    static func hasPicture(_ place: Place, person: Int? = nil) -> Bool {
        let look = current(place, person: person)
        return look == "photo" || look.hasPrefix("placeart-")
    }

    /// An icon from the name ("Home", "Work"), for the map itself.
    static func nameIcon(_ place: Place) -> String {
        let name = place.name.lowercased()
        if name.contains("home") { return "home-blue" }
        if name.contains("work") || name.contains("office") { return "work" }
        if name.contains("school") || name.contains("college") { return "school" }
        if name.contains("gym") { return "gym" }
        if name.contains("store") || name.contains("grocery") { return "groceries" }
        return "pin"
    }

    /// The chosen look, or a sensible one from the name ("Home", "Work").
    static func current(_ place: Place, person: Int? = nil) -> String {
        if let saved = UserDefaults.standard.string(forKey: key(place.id)) { return saved }
        let name = place.name.lowercased()
        if name.contains("home") { return "home-blue" }
        if name.contains("work") || name.contains("office") { return "work" }
        if name.contains("school") || name.contains("college") { return "school" }
        if name.contains("gym") { return "gym" }
        if name.contains("store") || name.contains("grocery") { return "groceries" }
        return "pin"
    }
}

/// A place on the map: its picture or icon, a bit bigger than a dot.
struct PlaceMarkerView: View {
    let place: Place
    var size: CGFloat = 34
    /// Bump to redraw after the look changes.
    var version = 0
    /// Whose look to show (a person's own pick for this place), if any.
    var personId: Int? = nil
    /// On the map itself: the picked icon or 3D picture, but never a photo.
    var iconOnly = false
    @AppStorage(PlaceLook.versionKey) private var lookVersion = 0

    var body: some View {
        let picked = PlaceLook.current(place, person: personId)
        let look = iconOnly && picked == "photo" ? PlaceLook.nameIcon(place) : picked
        let owner = PlaceLook.owner(place, person: personId)
        Group {
            if look == "photo", let image = UIImage(contentsOfFile: PlaceLook.photoFile(place.id, person: owner).path) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
            } else if look.hasPrefix("placeart-"), UIImage(named: look) != nil {
                let scale: CGFloat = iconOnly ? 1.45 : look.hasPrefix("placeart-3d-") ? 1.9 : 1.5
                Image(look).resizable().scaledToFit().frame(width: size * scale, height: size * scale)
            } else {
                let option = PlaceLook.allOptions.first { $0.id == look } ?? PlaceLook.allOptions.last!
                PlaceIconBadge(option: option, size: size)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .id("\(place.id)-\(personId ?? 0)-\(version)-\(lookVersion)")
    }
}

/// An icon on a soft gradient circle.
struct PlaceIconBadge: View {
    let option: PlaceLook.Option
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: option.symbol)
            .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [option.color, option.color.opacity(0.7)], startPoint: .top, endPoint: .bottom), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: max(2, size * 0.07)))
    }
}

/// "Pick a look for this place": a map preview with the look on it, groups of
/// looks to choose from, or your own photo.
struct PlaceLookPicker: View {
    @Environment(\.dismiss) private var dismiss
    let place: Place
    /// Set when picked from someone's card (the look still changes everywhere).
    var personId: Int? = nil
    var personName: String? = nil
    var saved: () -> Void = {}
    @State private var choice = ""
    /// Always opens on the first tab, the 3D pictures.
    @State private var group = "3D"
    /// Tapping the map makes it big (and movable) and leaves two rows of looks.
    @State private var mapOpen = false
    @State private var camera: MapCameraPosition = .automatic
    /// Pinching the big map zooms the picture, not the map.
    @State private var zoom: CGFloat = 1
    @State private var pinchStart: CGFloat = 1
    @State private var titleShowing = true
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photo: UIImage?

    var body: some View {
        VStack(spacing: 0) {
            placeMap
                .frame(minHeight: 172, maxHeight: mapOpen ? .infinity : 172)
            handle
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Choose how \(place.name.isEmpty ? "this place" : place.name) looks").font(.sentient(23, .bold))
                        Text("Changes it everywhere: Places, the place's page and every card. Kept on this phone; everyone in your group picks their own.")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY > 0 } action: { titleShowing = $0 }
                        Group {
                            if group == "3D" { threeDGrid } else { lookGrid }
                        }
                        .id("looks")
                        HStack(spacing: 8) {
                            groupButton("3D", "cube.fill")
                            ForEach(PlaceLook.groups) { g in
                                groupButton(g.id, g.symbol)
                            }
                            groupButton("Mine", "photo")
                        }
                        Button("Save this look") {
                            let defaults = UserDefaults.standard
                            defaults.set(choice, forKey: PlaceLook.key(place.id))
                            defaults.set(defaults.integer(forKey: PlaceLook.versionKey) + 1, forKey: PlaceLook.versionKey)
                            saved()
                            dismiss()
                        }
                        .buttonStyle(.pill(.strong))
                        .disabled(choice.isEmpty)
                    }
                    .padding(16)
                }
                .frame(maxHeight: mapOpen ? 290 : .infinity)
                // With the map big, swiping up on the pictures opens them back up.
                .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                    if mapOpen && drag.translation.height < -40 && abs(drag.translation.height) > abs(drag.translation.width) {
                        setMapOpen(false)
                    }
                }, including: mapOpen ? .all : .subviews)
                .onChange(of: mapOpen) { _, open in
                    // Skip past the title, so the two rows are both pictures.
                    if open && titleShowing { withAnimation(.snappy) { scroller.scrollTo("looks", anchor: .top) } }
                }
            }
        }
        .background(Color.hubBackground)
        .fontDesign(.rounded)
        .interactiveDismissDisabled(mapOpen)
        .onAppear {
            camera = .region(startRegion)
            choice = PlaceLook.current(place, person: personId)
            photo = UIImage(contentsOfFile: PlaceLook.photoFile(place.id, person: PlaceLook.owner(place, person: personId) ?? personId).path)
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                defer { pickedPhoto = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                let side = min(600, max(image.size.width, image.size.height))
                let scale = side / max(image.size.width, image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let jpeg = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.85) { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
                try? jpeg.write(to: PlaceLook.photoFile(place.id, person: personId), options: .atomic)
                photo = UIImage(data: jpeg)
                choice = "photo"
            }
        }
    }

    private var startRegion: MKCoordinateRegion {
        MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 450, longitudinalMeters: 450)
    }

    private func setMapOpen(_ open: Bool) {
        guard open != mapOpen else { return }
        withAnimation(.snappy) {
            mapOpen = open
            if !open { zoom = 1; pinchStart = 1 }
        }
    }

    /// The place with the look on it. The map itself stays still, like a
    /// picture. Small: tap to make it big. Big: pinch to zoom the look, double
    /// tap to put it back.
    private var placeMap: some View {
        Map(position: $camera, interactionModes: []) {}
            .mapStyle(.standard(pointsOfInterest: .excludingAll)).mapAppearance()
            .allowsHitTesting(false)
            .overlay {
                preview
                    .id("\(choice)-\(photo?.hash ?? 0)")
                    .scaleEffect(zoom)
                    .allowsHitTesting(false)
            }
            .clipped()
            .overlay {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if mapOpen { withAnimation(.snappy) { zoom = zoom > 1.05 ? 1 : 2.2 } }
                    }
                    .onTapGesture { if !mapOpen { setMapOpen(true) } }
                    .gesture(MagnifyGesture()
                        .onChanged { value in
                            if !mapOpen { setMapOpen(true) }
                            zoom = min(3.5, max(1, pinchStart * value.magnification))
                        }
                        .onEnded { _ in pinchStart = zoom })
            }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.rounded(13, .bold))
                    .frame(width: 33, height: 33).background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(11)
        }
    }

    /// Between the map and the looks: tap or drag to resize.
    private var handle: some View {
        Button { setMapOpen(!mapOpen) } label: {
            Image(systemName: mapOpen ? "chevron.compact.up" : "chevron.compact.down")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highPriorityGesture(DragGesture(minimumDistance: 12).onEnded { drag in
            if abs(drag.translation.height) > 20 { setMapOpen(drag.translation.height > 0) }
        })
        .accessibilityLabel(mapOpen ? "Show more pictures" : "Make the map bigger")
    }

    @ViewBuilder private var preview: some View {
        if choice == "photo", let photo {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(width: 79, height: 79).clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 4))
                .shadow(radius: 6)
        } else if choice.hasPrefix("placeart-") {
            Image(choice).resizable().scaledToFit().frame(width: 123, height: 123).shadow(radius: 6)
        } else if let option = PlaceLook.allOptions.first(where: { $0.id == choice }) {
            PlaceIconBadge(option: option, size: 96).shadow(radius: 6)
        }
    }

    /// The icons of a group, or your own photo and pictures.
    private var lookGrid: some View {
        let options = PlaceLook.groups.first { $0.id == group }?.options ?? []
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            if group == "Mine" {
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled").font(.rounded(25))
                        Text("Your photo").font(.rounded(11, .bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(choice == "photo" ? Color.brand : .clear, lineWidth: 3))
                }
                .buttonStyle(.plain)
                ForEach(PlaceLook.artNames, id: \.self) { name in
                    tile(selected: choice == name) { choice = name } content: {
                        Image(name).resizable().scaledToFit().padding(6)
                    }
                }
            } else {
                ForEach(options) { option in
                    tile(selected: choice == option.id) { choice = option.id } content: {
                        PlaceIconBadge(option: option, size: 58)
                    }
                }
            }
        }
    }

    /// The 3D miniatures, a section each for homes, work, school, places and unusual.
    private var threeDGrid: some View {
        // One grid with a heading per section (several grids in one scroll
        // made fast scrolling jump back up).
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(PlaceLook.threeD, id: \.section) { section in
                Section {
                    ForEach(section.models) { model in
                        tile(selected: choice == model.id) { choice = model.id } content: {
                            ThreeDThumb(name: model.id)
                                .frame(maxWidth: .infinity)
                                .frame(height: 108)
                                .padding(4)
                                .accessibilityLabel(model.label)
                        }
                        .frame(height: 116)
                    }
                } header: {
                    Text(section.section.uppercased())
                        .font(.rounded(12, .bold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 10)
                }
            }
        }
    }

    private func groupButton(_ id: String, _ symbol: String) -> some View {
        Button { withAnimation(.snappy) { group = id } } label: {
            Image(systemName: symbol)
                .font(.rounded(15, .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(group == id ? Color.onStrong : .primary)
                .background(group == id ? Color.strong : Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id)
    }

    private func tile<Content: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(selected ? Color.brand.opacity(0.14) : Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected ? Color.brand : .clear, lineWidth: 3))
        }
        .buttonStyle(.plain)
    }
}


/// A 3D picture shrunk once to tile size and kept, so scrolling the grid fast
/// doesn't decode the big image over and over.
struct ThreeDThumb: View {
    let name: String
    @State private var image: UIImage?

    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Group {
            if let image = image ?? Self.cache.object(forKey: name as NSString) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: name) {
            if let cached = Self.cache.object(forKey: name as NSString) { image = cached; return }
            guard let full = UIImage(named: name) else { return }
            // Sharp at three per row, never bigger than the picture itself.
            let side = min(324, full.size.width * full.scale)
            let small = await full.byPreparingThumbnail(ofSize: CGSize(width: side, height: side)) ?? full
            Self.cache.setObject(small, forKey: name as NSString)
            image = small
        }
    }
}
