import ActivityKit
import Foundation

/// Live drive status: when someone you picked is driving, their drive shows on
/// your Lock Screen and in the Dynamic Island until they stop.
@MainActor
enum LiveDrives {
    /// Settings › Driving & vehicles › Live drive status.
    static let enabledKey = "liveDrive.on"
    /// People whose drives you DON'T want shown (everyone else is shown).
    static let hiddenKey = "liveDrive.hidden"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var hidden: Set<Int> {
        get { Set(UserDefaults.standard.array(forKey: hiddenKey) as? [Int] ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenKey) }
    }

    static func shows(_ userId: Int) -> Bool { !hidden.contains(userId) }

    static func set(_ userId: Int, shown: Bool) {
        var h = hidden
        if shown { h.remove(userId) } else { h.insert(userId) }
        hidden = h
        if !shown { Task { await end(userId) } }
    }

    /// Driving: moving at least this fast (km/h).
    private static let drivingKmh = 16.0
    private static var started: [Int: Date] = [:]

    /// Start, update or end each person's drive from the latest spots.
    static func update(_ app: AppModel) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let me = app.profile?.userId
        let wanted = enabled
        let driving = app.peopleOnMap.filter { person in
            wanted && person.driver.userId != me && !person.isPaused && shows(person.driver.userId)
                && (person.speedKmh ?? 0) >= drivingKmh
                && Date().timeIntervalSince(person.timestamp) < 10 * 60
        }
        let drivingIds = Set(driving.map(\.driver.userId))

        for activity in Activity<DriveActivityAttributes>.activities where !drivingIds.contains(activity.attributes.userId) {
            started[activity.attributes.userId] = nil
            await activity.end(nil, dismissalPolicy: .after(.now.addingTimeInterval(5 * 60)))
        }

        for person in driving {
            let id = person.driver.userId
            let since = started[id] ?? person.timestamp
            started[id] = since
            let state = DriveActivityAttributes.ContentState(
                speed: Int((Units.miles ? (person.speedKmh ?? 0) / 1.609344 : (person.speedKmh ?? 0)).rounded()),
                speedUnit: Units.miles ? "mph" : "km/h",
                whereText: await whereText(person),
                startedAt: since,
                batteryPct: person.batteryPct.map { Int($0) },
                alert: nil
            )
            let content = ActivityContent(state: state, staleDate: .now.addingTimeInterval(15 * 60))
            if let activity = Activity<DriveActivityAttributes>.activities.first(where: { $0.attributes.userId == id }) {
                await activity.update(content)
            } else {
                let attributes = DriveActivityAttributes(userId: id, name: person.driver.name, colorHex: person.driver.markerColor)
                _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
            }
        }
    }

    static func end(_ userId: Int) async {
        for activity in Activity<DriveActivityAttributes>.activities where activity.attributes.userId == userId {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func endAll() async {
        for activity in Activity<DriveActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static var streets: [Int: (Date, String)] = [:]

    /// A street name, looked up at most once a minute per person.
    private static func whereText(_ person: LivePerson) async -> String {
        let id = person.driver.userId
        if let (at, text) = streets[id], Date().timeIntervalSince(at) < 60 { return text }
        let text = await SafetyCenter.addressLine(for: .init(latitude: person.latitude, longitude: person.longitude))
            .map { "Near \($0.split(separator: ",").first.map(String.init) ?? $0)" } ?? "Driving"
        streets[id] = (Date(), text)
        return text
    }
}
