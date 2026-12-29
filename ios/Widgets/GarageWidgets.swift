import AppIntents
import UIKit
import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets. They read what the app saved last
// time it refreshed, and tapping one opens the right spot in the app.

@main
struct GarageTrackerWidgets: WidgetBundle {
    var body: some Widget {
        PersonWidget()
        NextServiceWidget()
        QuickAddWidget()
        FuelWidget()
        FamilyWidget()
        FamilyGlanceWidget()
        UpNextWidget()
        ParkedWidget()
        DriveLiveActivity()
    }
}

// MARK: - Shared bits

private let brand = Color(red: 0.298, green: 0.518, blue: 0.902)

private extension Color {
    init(hexString: String?) {
        guard var text = hexString, text.hasPrefix("#") else { self = brand; return }
        text.removeFirst()
        let value = UInt32(text, radix: 16) ?? 0x4C84E6
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

private func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight, design: .rounded)
}

private var current: WidgetSnapshot { WidgetSnapshot.load() ?? .sample }

private func ago(_ date: Date) -> String {
    let minutes = Int(Date().timeIntervalSince(date) / 60)
    if minutes < 2 { return "now" }
    if minutes < 60 { return "\(minutes)m ago" }
    if minutes < 1440 { return "\(minutes / 60)h ago" }
    return "\(minutes / 1440)d ago"
}

private struct Avatar: View {
    let person: WidgetSnapshot.Person
    var size: CGFloat = 44

    var body: some View {
        Text(person.initials)
            .font(rounded(size * 0.38, .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hexString: person.colorHex).gradient, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}

private struct Ring: View {
    let due: WidgetSnapshot.Due
    var size: CGFloat = 56
    var line: CGFloat = 6

    var color: Color {
        switch due.status {
        case "overdue": return .red
        case "soon": return Color(red: 0.12, green: 0.31, blue: 0.70)
        default: return Color(hexString: due.colorHex)
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: line)
            Circle().trim(from: 0, to: max(0.03, due.life ?? 0))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: due.symbol).font(.system(size: size * 0.34, weight: .semibold, design: .rounded)).foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Picking a person, a vehicle, a quick action

struct PersonEntity: AppEntity {
    let id: Int
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Person"
    static var defaultQuery = PersonQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PersonQuery: EntityQuery {
    func entities(for identifiers: [Int]) async throws -> [PersonEntity] {
        current.people.filter { identifiers.contains($0.id) }.map { PersonEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [PersonEntity] {
        current.people.map { PersonEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> PersonEntity? {
        let people = current.people
        return (people.first { !$0.isMe } ?? people.first).map { PersonEntity(id: $0.id, name: $0.name) }
    }
}

struct CarEntity: AppEntity {
    let id: String
    let title: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Vehicle"
    static var defaultQuery = CarQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct CarQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CarEntity] {
        current.cars.filter { identifiers.contains($0.id) }.map { CarEntity(id: $0.id, title: $0.title) }
    }

    func suggestedEntities() async throws -> [CarEntity] {
        current.cars.map { CarEntity(id: $0.id, title: $0.title) }
    }
}

enum QuickAction: String, AppEnum {
    case fillUp, pickJob, oilChange, tireRotation, carWash, inspection, brakes, wipers

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Quick add"
    static var caseDisplayRepresentations: [QuickAction: DisplayRepresentation] = [
        .fillUp: "Fill up",
        .pickJob: "Log a service (pick the job)",
        .oilChange: "Oil change",
        .tireRotation: "Tire rotation",
        .carWash: "Car wash",
        .inspection: "Inspection",
        .brakes: "Brakes",
        .wipers: "Wiper blades",
    ]

    var title: String {
        switch self {
        case .fillUp: return "Fill up"
        case .pickJob: return "Log service"
        case .oilChange: return "Oil change"
        case .tireRotation: return "Tire rotation"
        case .carWash: return "Car wash"
        case .inspection: return "Inspection"
        case .brakes: return "Brakes"
        case .wipers: return "Wipers"
        }
    }

    var symbol: String {
        switch self {
        case .fillUp: return "fuelpump.fill"
        case .pickJob: return "wrench.adjustable.fill"
        case .oilChange: return "drop.fill"
        case .tireRotation: return "arrow.triangle.2.circlepath"
        case .carWash: return "sparkles"
        case .inspection: return "checkmark.seal.fill"
        case .brakes: return "exclamationmark.octagon.fill"
        case .wipers: return "windshield.front.and.wiper"
        }
    }

    var color: Color {
        switch self {
        case .fillUp, .carWash, .wipers: return Color(red: 0.50, green: 0.70, blue: 0.96)
        case .pickJob, .inspection: return brand
        case .oilChange, .tireRotation: return Color(red: 0.12, green: 0.31, blue: 0.70)
        case .brakes: return Color(red: 0.09, green: 0.19, blue: 0.42)
        }
    }

    var code: String? {
        switch self {
        case .fillUp, .pickJob: return nil
        case .oilChange: return "engine_oil_filter"
        case .tireRotation: return "tire_rotation"
        case .carWash: return "car_wash"
        case .inspection: return "state_inspection"
        case .brakes: return "brake_pads"
        case .wipers: return "wiper_blades"
        }
    }
}

struct PersonIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Person"
    static var description = IntentDescription("Where someone is, their battery, and a tap to open them.")
    @Parameter(title: "Person") var person: PersonEntity?
}

struct VehicleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Vehicle"
    static var description = IntentDescription("What's due next. Leave the vehicle empty to show whichever needs it most.")
    @Parameter(title: "Vehicle") var car: CarEntity?
}

struct FuelIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Fill-up"
    static var description = IntentDescription("One tap to log a fill-up and snap the receipt.")
    @Parameter(title: "Vehicle") var car: CarEntity?
}

struct QuickAddIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Quick add"
    static var description = IntentDescription("One tap to log a fill-up or a job.")
    @Parameter(title: "What", default: .fillUp) var action: QuickAction
    @Parameter(title: "Vehicle") var car: CarEntity?
}

// MARK: - Timelines

struct SnapshotEntry<Intent>: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let intent: Intent?
}

struct PersonProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry<PersonIntent> {
        SnapshotEntry(date: Date(), snapshot: .sample, intent: nil)
    }

    func snapshot(for configuration: PersonIntent, in context: Context) async -> SnapshotEntry<PersonIntent> {
        SnapshotEntry(date: Date(), snapshot: context.isPreview ? .sample : current, intent: configuration)
    }

    func timeline(for configuration: PersonIntent, in context: Context) async -> Timeline<SnapshotEntry<PersonIntent>> {
        // The app asks for a refresh whenever it has news; this is a fallback.
        Timeline(entries: [SnapshotEntry(date: Date(), snapshot: current, intent: configuration)], policy: .after(Date().addingTimeInterval(15 * 60)))
    }
}

struct VehicleProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry<VehicleIntent> {
        SnapshotEntry(date: Date(), snapshot: .sample, intent: nil)
    }

    func snapshot(for configuration: VehicleIntent, in context: Context) async -> SnapshotEntry<VehicleIntent> {
        SnapshotEntry(date: Date(), snapshot: context.isPreview ? .sample : current, intent: configuration)
    }

    func timeline(for configuration: VehicleIntent, in context: Context) async -> Timeline<SnapshotEntry<VehicleIntent>> {
        // The app asks for a refresh whenever it has news; this is a fallback.
        Timeline(entries: [SnapshotEntry(date: Date(), snapshot: current, intent: configuration)], policy: .after(Date().addingTimeInterval(15 * 60)))
    }
}

struct QuickAddProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry<QuickAddIntent> {
        SnapshotEntry(date: Date(), snapshot: .sample, intent: nil)
    }

    func snapshot(for configuration: QuickAddIntent, in context: Context) async -> SnapshotEntry<QuickAddIntent> {
        SnapshotEntry(date: Date(), snapshot: context.isPreview ? .sample : current, intent: configuration)
    }

    func timeline(for configuration: QuickAddIntent, in context: Context) async -> Timeline<SnapshotEntry<QuickAddIntent>> {
        // The app asks for a refresh whenever it has news; this is a fallback.
        Timeline(entries: [SnapshotEntry(date: Date(), snapshot: current, intent: configuration)], policy: .after(Date().addingTimeInterval(15 * 60)))
    }
}

struct FuelProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry<FuelIntent> {
        SnapshotEntry(date: Date(), snapshot: .sample, intent: nil)
    }

    func snapshot(for configuration: FuelIntent, in context: Context) async -> SnapshotEntry<FuelIntent> {
        SnapshotEntry(date: Date(), snapshot: context.isPreview ? .sample : current, intent: configuration)
    }

    func timeline(for configuration: FuelIntent, in context: Context) async -> Timeline<SnapshotEntry<FuelIntent>> {
        // The app asks for a refresh whenever it has news; this is a fallback.
        Timeline(entries: [SnapshotEntry(date: Date(), snapshot: current, intent: configuration)], policy: .after(Date().addingTimeInterval(15 * 60)))
    }
}

struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry<PersonIntent> { SnapshotEntry(date: Date(), snapshot: .sample, intent: nil) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry<PersonIntent>) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview ? .sample : current, intent: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry<PersonIntent>>) -> Void) {
        completion(Timeline(entries: [SnapshotEntry(date: Date(), snapshot: current, intent: nil)], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

// MARK: - Person

struct PersonWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PersonWidget", intent: PersonIntent.self, provider: PersonProvider()) { entry in
            PersonWidgetView(entry: entry)
        }
        .configurationDisplayName("Person")
        .description("Where someone is, at a glance. Tap to open them.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
        .promptsForUserConfiguration()
    }
}

struct PersonWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry<PersonIntent>

    private var person: WidgetSnapshot.Person? {
        let people = entry.snapshot.people
        if let id = entry.intent?.person?.id, let match = people.first(where: { $0.id == id }) { return match }
        return people.first { !$0.isMe } ?? people.first
    }

    var body: some View {
        Group {
            if let person {
                switch family {
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Text(person.initials).font(rounded(16, .heavy))
                            if let battery = person.battery { Text("\(battery)%").font(rounded(10, .semibold)) }
                        }
                    }
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        Text(person.firstName).font(rounded(15, .heavy))
                        Text(person.status).font(rounded(13)).lineLimit(1)
                        Text([person.battery.map { "\($0)%" }, ago(person.updated)].compactMap { $0 }.joined(separator: " · ")).font(rounded(11))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemMedium:
                    HStack(spacing: 14) {
                        Avatar(person: person, size: 64)
                        details(person)
                        Spacer(minLength: 0)
                    }
                default:
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Avatar(person: person, size: 46)
                            Spacer()
                            if let battery = person.battery { batteryChip(battery) }
                        }
                        Spacer(minLength: 0)
                        details(person)
                    }
                }
            } else {
                Text("Open GarageTracker to see your family here.").font(rounded(13)).foregroundStyle(.secondary)
            }
        }
        .widgetURL(person.map { WidgetLink.person($0.id) } ?? WidgetLink.map)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func details(_ person: WidgetSnapshot.Person) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(person.firstName).font(rounded(18, .heavy)).lineLimit(1)
            Text(person.status).font(rounded(14, .semibold)).foregroundStyle(brand).lineLimit(2)
            Text("Updated \(ago(person.updated))").font(rounded(12)).foregroundStyle(.secondary)
        }
    }

    private func batteryChip(_ battery: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: battery <= 15 ? "battery.25percent" : "battery.75percent")
            Text("\(battery)%")
        }
        .font(rounded(11, .bold))
        .foregroundStyle(battery <= 15 ? .red : .secondary)
    }
}

// MARK: - Next service

struct NextServiceWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NextServiceWidget", intent: VehicleIntent.self, provider: VehicleProvider()) { entry in
            NextServiceView(entry: entry)
        }
        .configurationDisplayName("Next service")
        .description("What's due next, with how much life is left.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct NextServiceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry<VehicleIntent>

    private var car: WidgetSnapshot.Car? {
        let cars = entry.snapshot.cars
        if let id = entry.intent?.car?.id, let match = cars.first(where: { $0.id == id }) { return match }
        let rank = ["overdue": 0, "soon": 1, "good": 2]
        return cars.filter { $0.due != nil }.min { (rank[$0.due!.status] ?? 3, $0.due!.life ?? 1) < (rank[$1.due!.status] ?? 3, $1.due!.life ?? 1) } ?? cars.first
    }

    var body: some View {
        Group {
            if let car, let due = car.due {
                switch family {
                case .accessoryCircular:
                    Gauge(value: due.life ?? 0) { Image(systemName: due.symbol) }
                        .gaugeStyle(.accessoryCircularCapacity)
                case .accessoryInline:
                    Text("\(due.title): \(due.text.replacingOccurrences(of: "Next in about ", with: ""))")
                case .accessoryRectangular:
                    HStack(spacing: 8) {
                        Gauge(value: due.life ?? 0) { Image(systemName: due.symbol) }.gaugeStyle(.accessoryCircularCapacity).scaleEffect(0.8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(due.title).font(rounded(14, .heavy))
                            Text(due.text.replacingOccurrences(of: "Next in about ", with: "In ")).font(rounded(12)).lineLimit(2)
                        }
                    }
                case .systemMedium:
                    HStack(spacing: 16) {
                        Ring(due: due, size: 84, line: 9)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(car.title.uppercased()).font(rounded(11, .heavy)).foregroundStyle(.secondary).lineLimit(1)
                            Text(due.title).font(rounded(20, .heavy)).lineLimit(1)
                            Text(due.text).font(rounded(14, .semibold)).foregroundStyle(due.status == "good" ? Color.secondary : Ring(due: due).color).lineLimit(2)
                            if let odometer = car.odometer { Text(odometer).font(rounded(12)).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                    }
                default:
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            Ring(due: due, size: 50)
                            Spacer()
                            if due.status != "good" {
                                Text(due.status == "overdue" ? "OVERDUE" : "SOON").font(rounded(10, .heavy))
                                    .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Ring(due: due).color, in: Capsule())
                            }
                        }
                        Spacer(minLength: 0)
                        Text(due.title).font(rounded(16, .heavy)).lineLimit(1)
                        Text(due.text.replacingOccurrences(of: "Next in about ", with: "In ")).font(rounded(12, .semibold)).foregroundStyle(.secondary).lineLimit(2)
                        Text(car.title).font(rounded(11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.green)
                    Text("Nothing due").font(rounded(16, .heavy))
                    Text("Log an oil change to start tracking.").font(rounded(12)).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(car.map { WidgetLink.car($0.id) } ?? WidgetLink.garage)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

// MARK: - Quick add

struct QuickAddWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QuickAddWidget", intent: QuickAddIntent.self, provider: QuickAddProvider()) { entry in
            QuickAddView(entry: entry)
        }
        .configurationDisplayName("Quick add")
        .description("One tap to log a fill-up or a job you pick.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct QuickAddView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry<QuickAddIntent>

    private var action: QuickAction { entry.intent?.action ?? .fillUp }
    private var carID: String? { entry.intent?.car?.id }
    private var carTitle: String? { entry.intent?.car?.title ?? (entry.snapshot.cars.count == 1 ? entry.snapshot.cars.first?.title : nil) }

    private var link: URL {
        action == .fillUp ? WidgetLink.fuel(car: carID) : WidgetLink.log(car: carID, code: action.code)
    }

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: action.symbol).font(.system(size: 22, weight: .semibold, design: .rounded))
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack {
                        Circle().fill(action.color.gradient).frame(width: 52, height: 52)
                        Image(systemName: action.symbol).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill").foregroundStyle(action.color)
                        Text(action.title).font(rounded(17, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    if let carTitle { Text(carTitle).font(rounded(12)).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .widgetURL(link)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

// MARK: - Family and garage overview

struct FamilyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FamilyWidget", provider: StaticProvider()) { entry in
            FamilyView(entry: entry)
        }
        .configurationDisplayName("Family & garage")
        .description("Everyone at a glance, plus what's due and what you've spent.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct FamilyView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry<PersonIntent>

    var body: some View {
        let snapshot = entry.snapshot
        let people = Array(snapshot.people.prefix(family == .systemLarge ? 5 : 3))
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 6) {
            HStack {
                Text(snapshot.groupName).font(rounded(15, .heavy)).lineLimit(1)
                Spacer()
                Text(ago(snapshot.updated)).font(rounded(11)).foregroundStyle(.secondary)
            }
            if people.isEmpty {
                Text("Connect your family server in the app to see everyone here.").font(rounded(12)).foregroundStyle(.secondary)
            }
            ForEach(people) { person in
                Link(destination: WidgetLink.person(person.id)) {
                    HStack(spacing: 10) {
                        Avatar(person: person, size: family == .systemLarge ? 38 : 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(person.firstName).font(rounded(14, .bold)).lineLimit(1)
                            Text(person.status).font(rounded(12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let battery = person.battery {
                            Text("\(battery)%").font(rounded(11, .bold)).foregroundStyle(battery <= 15 ? .red : .secondary)
                        }
                    }
                }
            }
            if family == .systemLarge {
                Divider()
                HStack {
                    Text("Garage").font(rounded(15, .heavy))
                    Spacer()
                    Text("Spent this month \(snapshot.spentThisMonth.formatted(.currency(code: snapshot.currencyCode).precision(.fractionLength(0))))")
                        .font(rounded(11, .semibold)).foregroundStyle(.secondary)
                }
                ForEach(snapshot.cars.prefix(3)) { car in
                    Link(destination: WidgetLink.car(car.id)) {
                        HStack(spacing: 10) {
                            if let due = car.due { Ring(due: due, size: 34, line: 4) } else {
                                Image(systemName: "car.fill").frame(width: 34, height: 34).foregroundStyle(brand)
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(car.title).font(rounded(14, .bold)).lineLimit(1)
                                Text(car.due.map { "\($0.title): \($0.text.replacingOccurrences(of: "Next in about ", with: "in "))" } ?? "Nothing due")
                                    .font(rounded(12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(WidgetLink.map)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}


// MARK: - Fill-up

/// A big fuel pump: tap it and the app opens straight to a new fill-up for
/// this vehicle, with the receipt camera ready.
struct FuelWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FuelWidget", intent: FuelIntent.self, provider: FuelProvider()) { entry in
            FuelWidgetView(entry: entry)
        }
        .configurationDisplayName("Fill-up")
        .description("Tap to log a fill-up and take a picture of the receipt.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
        .promptsForUserConfiguration()
    }
}

struct FuelWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry<FuelIntent>

    private var car: WidgetSnapshot.Car? {
        let cars = entry.snapshot.cars
        if let id = entry.intent?.car?.id { return cars.first { $0.id == id } }
        return cars.count == 1 ? cars.first : nil
    }

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "fuelpump.fill").font(.system(size: 24, weight: .semibold, design: .rounded))
                }
            } else {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: 54, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                    Text(car?.title ?? "Pick a vehicle")
                        .font(rounded(14, .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .widgetURL(WidgetLink.fuel(car: car?.id ?? entry.intent?.car?.id, scan: true))
        .fontDesign(.rounded)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.62, blue: 0.97), Color(red: 0.12, green: 0.31, blue: 0.70)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}


// MARK: - Live drive status

struct DriveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            DriveActivityContent(context: context)
                .fontDesign(.rounded)
                .activityBackgroundTint(Color(red: 0.11, green: 0.17, blue: 0.27).opacity(0.92))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "garagetracker://person/\(context.attributes.userId)"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        DriveAvatar(attributes: context.attributes, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.firstName).font(rounded(15, .bold))
                            Text("Driving").font(rounded(12)).foregroundStyle(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(context.state.speed)").font(rounded(26, .bold)).monospacedDigit()
                        Text(context.state.speedUnit).font(rounded(11)).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(context.state.whereText, systemImage: "location.fill").font(rounded(13)).lineLimit(1)
                        Spacer()
                        Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false)
                            .font(rounded(13, .semibold)).monospacedDigit()
                            .frame(width: 60, alignment: .trailing)
                    }
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                DriveAvatar(attributes: context.attributes, size: 22)
            } compactTrailing: {
                Text("\(context.state.speed)").font(rounded(14, .bold)).monospacedDigit()
            } minimal: {
                DriveAvatar(attributes: context.attributes, size: 22)
            }
            .widgetURL(URL(string: "garagetracker://person/\(context.attributes.userId)"))
        }
        // The small size is what CarPlay's Dashboard (and the Watch) show.
        .supplementalActivityFamilies([.small])
    }
}

/// Picks the Lock Screen layout or the compact one for CarPlay.
struct DriveActivityContent: View {
    @Environment(\.activityFamily) private var activityFamily
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        if activityFamily == .small {
            DriveCarPlayView(context: context)
        } else {
            DriveLockScreenView(context: context)
        }
    }
}

/// Big and simple for a car screen: who, how fast, and for how long.
struct DriveCarPlayView: View {
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        HStack(spacing: 10) {
            DriveAvatar(attributes: context.attributes, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(context.attributes.firstName) is driving").font(rounded(15, .bold)).lineLimit(1)
                Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false)
                    .font(rounded(12, .semibold)).monospacedDigit().opacity(0.8)
            }
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                Text("\(context.state.speed)").font(rounded(24, .bold)).monospacedDigit()
                Text(context.state.speedUnit).font(rounded(10, .semibold)).opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
    }
}

struct DriveAvatar: View {
    let attributes: DriveActivityAttributes
    var size: CGFloat

    var body: some View {
        Text(attributes.initials)
            .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hexString: attributes.colorHex), in: Circle())
    }
}

struct DriveLockScreenView: View {
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        HStack(spacing: 14) {
            DriveAvatar(attributes: context.attributes, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(context.attributes.firstName) is driving").font(rounded(16, .bold))
                Text(context.state.whereText).font(rounded(13)).opacity(0.8).lineLimit(1)
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 11, weight: .semibold, design: .rounded))
                    Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                    if let battery = context.state.batteryPct {
                        Text("·")
                        Image(systemName: battery < 20 ? "battery.25percent" : "battery.75percent")
                        Text("\(battery)%")
                    }
                }
                .font(rounded(12, .semibold))
                .opacity(0.8)
            }
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                Text("\(context.state.speed)").font(rounded(34, .bold)).monospacedDigit()
                Text(context.state.speedUnit).font(rounded(12, .semibold)).opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

// MARK: - At a glance (made for CarPlay, works on the Home Screen too)

/// Up to three people, big and simple: who, where, how far.
struct FamilyGlanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FamilyGlanceWidget", provider: StaticProvider()) { entry in
            FamilyGlanceView(entry: entry)
        }
        .configurationDisplayName("Family at a glance")
        .description("Who's home, who's driving and how far away. Made for CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct FamilyGlanceView: View {
    let entry: SnapshotEntry<PersonIntent>

    var body: some View {
        let others = entry.snapshot.people.filter { !$0.isMe }
        VStack(alignment: .leading, spacing: 7) {
            if others.isEmpty {
                Image(systemName: "person.2.fill").font(.system(size: 22, design: .rounded)).foregroundStyle(brand)
                Text("Your group shows here").font(rounded(13, .semibold))
            }
            ForEach(others.prefix(3)) { person in
                HStack(spacing: 7) {
                    Avatar(person: person, size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Text(person.firstName).font(rounded(13, .bold)).lineLimit(1)
                            if let distance = person.distance {
                                Text(distance).font(rounded(11, .semibold)).foregroundStyle(brand).lineLimit(1)
                            }
                        }
                        Text(person.status).font(rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(WidgetLink.map)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

/// The most urgent job across your vehicles, like "Oil change in 412 mi".
struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpNextWidget", provider: StaticProvider()) { entry in
            UpNextView(entry: entry)
        }
        .configurationDisplayName("Up next for your cars")
        .description("Whatever is due soonest across your vehicles. Made for CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct UpNextView: View {
    let entry: SnapshotEntry<PersonIntent>

    var body: some View {
        let order = ["overdue": 0, "soon": 1, "good": 2]
        let pick = entry.snapshot.cars
            .compactMap { car in car.due.map { (car, $0) } }
            .min { (order[$0.1.status] ?? 3, $0.1.life ?? 1) < (order[$1.1.status] ?? 3, $1.1.life ?? 1) }
        VStack(alignment: .leading, spacing: 6) {
            if let car = pick?.0, let due = pick?.1 {
                HStack {
                    Ring(due: due, size: 40, line: 5)
                    Spacer()
                    if due.status == "overdue" {
                        Text("Due").font(rounded(11, .bold)).foregroundStyle(.red)
                    }
                }
                Spacer(minLength: 0)
                Text(due.title).font(rounded(15, .bold)).lineLimit(1)
                Text(due.text.replacingOccurrences(of: "Next in about ", with: "In "))
                    .font(rounded(12, .semibold)).foregroundStyle(due.status == "overdue" ? .red : .secondary).lineLimit(2)
                Text(car.title).font(rounded(11)).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 26, design: .rounded)).foregroundStyle(brand)
                Spacer(minLength: 0)
                Text("All caught up").font(rounded(15, .bold))
                Text("Nothing due on your vehicles").font(rounded(12)).foregroundStyle(.secondary)
            }
        }
        .widgetURL(pick.map { WidgetLink.car($0.0.id) } ?? WidgetLink.garage)
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

// MARK: - Parked

struct ParkedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParkedWidget", provider: StaticProvider()) { entry in
            ParkedWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Where I parked")
        .description("Your parked vehicles, and how long ago.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

struct ParkedWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    private var spot: WidgetSnapshot.Parked? { snapshot.parked?.first }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if let spot { Text("\(Image(systemName: "parkingsign.circle")) \(spot.place)") } else { Text("No parked spot") }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(spot?.carTitle ?? "Parked", systemImage: "parkingsign.circle.fill").font(.headline)
                    Text(spot?.place ?? "No parked spot yet").lineLimit(1)
                    if let spot { Text(spot.since, style: .relative).foregroundStyle(.secondary) }
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "parkingsign.circle.fill")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Text(spot?.carTitle ?? "Parked").font(rounded(13, .bold)).foregroundStyle(.white.opacity(0.85))
                    Text(spot?.place ?? "No parked spot yet")
                        .font(rounded(16, .bold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
                    if let spot {
                        Text(spot.since, style: .relative).font(rounded(12)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .widgetURL(spot.map { URL(string: "garagetracker://car/\($0.carId)") } ?? URL(string: "garagetracker://garage"))
        .fontDesign(.rounded)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.30, green: 0.52, blue: 0.90), Color(red: 0.11, green: 0.17, blue: 0.27)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
