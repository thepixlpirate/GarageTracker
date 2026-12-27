import AppIntents
import Foundation

// Siri and the Shortcuts app: "Where's Sam?", "Log gas", "When's my next
// oil change?", "Where did I park?". Answers come from what this phone
// already has (the same data the widgets use), so nothing goes anywhere new.

struct FamilyPersonEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Person"
    static let defaultQuery = FamilyPersonQuery()

    let id: Int
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct FamilyPersonQuery: EntityQuery, EntityStringQuery {
    private var people: [WidgetSnapshot.Person] { WidgetSnapshot.load()?.people ?? [] }

    func entities(for identifiers: [Int]) async throws -> [FamilyPersonEntity] {
        people.filter { identifiers.contains($0.id) }.map { FamilyPersonEntity(id: $0.id, name: $0.name) }
    }

    func entities(matching string: String) async throws -> [FamilyPersonEntity] {
        let text = string.lowercased()
        return people.filter { $0.name.lowercased().contains(text) }.map { FamilyPersonEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [FamilyPersonEntity] {
        people.filter { !$0.isMe }.map { FamilyPersonEntity(id: $0.id, name: $0.name) }
    }
}

struct WhereIsPersonIntent: AppIntent {
    static let title: LocalizedStringResource = "Where is someone?"
    static let description = IntentDescription("Says where someone in your family is and when it last updated.")

    @Parameter(title: "Person") var person: FamilyPersonEntity

    static var parameterSummary: some ParameterSummary { Summary("Where is \(\.$person)?") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let found = WidgetSnapshot.load()?.people.first(where: { $0.id == person.id }) else {
            return .result(dialog: "I couldn't find \(person.name) on your family map. Open GarageTracker to refresh it.")
        }
        let ago = found.updated.formatted(.relative(presentation: .named))
        var line = "\(found.firstName): \(found.status), updated \(ago)."
        if let battery = found.battery { line += " Battery \(battery)%." }
        return .result(dialog: "\(line)")
    }
}

struct NextServiceIntent: AppIntent {
    static let title: LocalizedStringResource = "What's due next?"
    static let description = IntentDescription("Says the next service due for each of your vehicles.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cars = WidgetSnapshot.load()?.cars ?? []
        let lines = cars.compactMap { car in car.due.map { "\(car.title): \($0.title). \($0.text)." } }
        if lines.isEmpty { return .result(dialog: "Nothing is due on your vehicles right now.") }
        return .result(dialog: "\(lines.joined(separator: " "))")
    }
}

struct WhereDidIParkIntent: AppIntent {
    static let title: LocalizedStringResource = "Where did I park?"
    static let description = IntentDescription("Says where your vehicle is parked.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let spot = WidgetSnapshot.load()?.parked?.first else {
            return .result(dialog: "I don't have a parked spot saved yet.")
        }
        let ago = spot.since.formatted(.relative(presentation: .named))
        return .result(dialog: "\(spot.carTitle) is parked: \(spot.place), since \(ago).")
    }
}

struct LogGasIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a fill-up"
    static let description = IntentDescription("Opens GarageTracker to log a fill-up and scan the receipt.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickActions.pending = URL(string: "garagetracker://fuel?scan=1")
        return .result()
    }
}

struct LogServiceIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a service"
    static let description = IntentDescription("Opens GarageTracker to log an oil change, tires or other service.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickActions.pending = URL(string: "garagetracker://log")
        return .result()
    }
}

struct GarageTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhereIsPersonIntent(),
            phrases: [
                "Where is \(\.$person) in \(.applicationName)",
                "Find \(\.$person) in \(.applicationName)",
                "Where's my family in \(.applicationName)",
            ],
            shortTitle: "Where is someone?",
            systemImageName: "person.crop.circle.badge.questionmark"
        )
        AppShortcut(
            intent: LogGasIntent(),
            phrases: ["Log gas in \(.applicationName)", "Log a fill-up in \(.applicationName)"],
            shortTitle: "Log gas",
            systemImageName: "fuelpump.fill"
        )
        AppShortcut(
            intent: NextServiceIntent(),
            phrases: ["What's due in \(.applicationName)", "When's my next oil change in \(.applicationName)"],
            shortTitle: "What's due next?",
            systemImageName: "wrench.and.screwdriver.fill"
        )
        AppShortcut(
            intent: WhereDidIParkIntent(),
            phrases: ["Where did I park in \(.applicationName)", "Find my car in \(.applicationName)"],
            shortTitle: "Where did I park?",
            systemImageName: "parkingsign.circle.fill"
        )
        AppShortcut(
            intent: LogServiceIntent(),
            phrases: ["Log a service in \(.applicationName)"],
            shortTitle: "Log a service",
            systemImageName: "wrench.fill"
        )
    }
}
