import SwiftData
import SwiftUI

/// For automated screenshots of single pages ("-gallery <name>" with "-demo").
/// The screenshot run walks through these names and saves a picture of each.
struct ScreenGallery: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @Query private var documents: [CarDocument]
    @Query private var fuel: [FuelEntry]
    let name: String

    static let names = [
        "start-family", "connect",
        "arrival-rule", "routine", "add-item", "item",
        "sos-intro", "safety-settings", "sos-incoming",
        "document", "odometer", "oil-life", "export", "fuel-detail",
        "dongle-pairing",
        "privacy", "who-looked", "location-sharing", "map-appearance",
        "privacy-security", "about", "credits", "privacy-promise",
        "notifications", "ring-permission", "person",
        "place-look",
    ]

    static var requested: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-gallery"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    var body: some View {
        NavigationStack {
            page
        }
    }

    @ViewBuilder private var page: some View {
        switch name {
        case "start-family": StartFamilyView()
        case "connect": ConnectView()
        case "join-code": JoinCodeView()
        case "new-group": NewGroupFlow { _ in }
        case "arrival-rule":
            ArrivalRuleEditView(rule: ArrivalRule(id: 0, userId: 2, placeId: app.places.first?.id ?? 0, kind: "arrive_by",
                                                  days: "1111100", minute: 8 * 60, enabled: true,
                                                  personName: "Sam Rivera", placeName: app.places.first?.name ?? "Home"),
                                isNew: true, members: [])
        case "routine":
            RoutineEditView(routine: PetRoutine(id: 0, petId: 1, title: "Morning walk", minute: 7 * 60, days: "1111111", notes: "", enabled: true), isNew: true)
        case "add-item": AddItemFlow()
        case "item":
            if let item = app.items.first { ItemDetailView(item: item) } else { Text("No items in the demo") }
        case "sos-intro": SOSIntroView()
        case "safety-settings": SafetySettingsView()
        case "sos-incoming":
            SOSIncomingView(event: SafetyEvent(id: 99, userId: 2, name: "Sam Rivera", avatarUrl: nil, kind: "sos",
                                               latitude: 39.7684, longitude: -86.1581, message: "", createdAt: .now, resolvedAt: nil),
                            preview: true)
        case "document":
            if let doc = documents.first { DocumentDetailView(document: doc) } else { Text("No documents in the demo") }
        case "odometer":
            if let car = cars.first { OdometerUpdateView(car: car) }
        case "oil-life":
            if let car = cars.first { OilLifeView(car: car) }
        case "export":
            if let car = cars.first { ExportSheet(car: car) }
        case "fuel-detail":
            if let entry = fuel.first { FuelDetailView(entry: entry) } else { Text("No fuel in the demo") }
        case "dongle":
            if let car = cars.first { DongleView(car: car) }
        case "dongle-pairing": DonglePairingView()
        case "my-trips": MyTripsView()
        case "mileage-log": MileageLogView()
        case "privacy": PrivacyScreen()
        case "who-looked": WhoLookedView()
        case "location-sharing": LocationSharingView()
        case "map-appearance": MapAppearanceView()
        case "privacy-security": PrivacySecurityView()
        case "about": AboutSettingsView()
        case "credits": CreditsView()
        case "privacy-promise": PrivacyPromiseView()
        case "notifications": MyNotificationsView(group: nil)
        case "ring-permission": RingPermissionView(groupName: "Rivera family", members: [])
        case "person":
            if let person = app.peopleOnMap.first(where: { $0.driver.userId != app.profile?.userId }) ?? app.peopleOnMap.first {
                PersonDetailView(person: person)
            }
        case "place-look":
            if let place = app.places.last {
                Color.hubBackground.sheet(isPresented: .constant(true)) { PlaceLookPicker(place: place) }
            }
        default: Text("Unknown page \(name)")
        }
    }
}
