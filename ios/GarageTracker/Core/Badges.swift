import Foundation
import SwiftData

/// Badges: small rewards for safe driving, car care and keeping good records.
///
/// Only the person who earns a badge sees it. Each badge has up to four
/// levels; the last is always "a year" and shows in green. Earned levels are
/// kept for good, even after old drives are deleted from the phone.
///
/// Nothing here ever shows while driving: new badges wait until the car has
/// been parked a few minutes (see `Badges.canShowNow`).
struct BadgeDef: Identifiable, Hashable {
    enum Group: String, CaseIterable {
        case driving = "Safe driving"
        case care = "Car care"
        case logging = "Logging and milestones"
        case setup = "Safety setup"
    }

    let id: String
    let group: Group
    let title: String
    /// Apple symbol.
    let symbol: String
    /// What earns it, e.g. "No phone use while driving".
    let what: String
    /// The goal for each level ([1] for one-time badges). The last level of a
    /// four-level badge is "a year".
    let goals: [Double]
    /// How a goal is said: "7 days", "25 drives".
    let unit: (Double) -> String

    var oneTime: Bool { goals.count == 1 }

    static func == (a: BadgeDef, b: BadgeDef) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func goalText(_ level: Int) -> String {
        guard !oneTime, level >= 1, level <= goals.count else { return "" }
        return level == goals.count ? "A year" : unit(goals[level - 1])
    }
}

/// Where someone stands on one badge.
struct BadgeProgress: Identifiable {
    let def: BadgeDef
    /// 0 (none yet) to the number of levels.
    let level: Int
    /// 0 to 1 toward the next level (1 when all are earned).
    let toNext: Double
    /// "22 of 30 days".
    let progressText: String
    /// When the current level was earned.
    let earnedAt: Date?
    var id: String { def.id }
    var done: Bool { level >= def.goals.count }
}

enum Badges {
    // MARK: - The badges

    private static func days(_ n: Double) -> String { "\(Int(n)) days" }
    private static func count(_ word: String) -> (Double) -> String { { "\(Int($0)) \(word)" } }
    private static func months(_ n: Double) -> String { n == 1 ? "1 month" : "\(Int(n)) months" }
    private static func distance(_ km: Double) -> String {
        Units.miles ? "\(Int((km / 1.609344).rounded()).formatted()) mi" : "\(Int(km.rounded()).formatted()) km"
    }

    static let all: [BadgeDef] = [
        // Safe driving: days in a row (with some driving in them).
        BadgeDef(id: "eyes", group: .driving, title: "Eyes on the road", symbol: "iphone.slash",
                 what: "No phone use while driving", goals: [7, 30, 100, 365], unit: days),
        BadgeDef(id: "stops", group: .driving, title: "Smooth stops", symbol: "hand.raised.fill",
                 what: "No hard braking", goals: [7, 30, 90, 365], unit: days),
        BadgeDef(id: "starts", group: .driving, title: "Easy starts", symbol: "leaf.arrow.triangle.circlepath",
                 what: "No fast starts", goals: [7, 30, 90, 365], unit: days),
        BadgeDef(id: "limit", group: .driving, title: "Under the limit", symbol: "gauge.with.dots.needle.33percent",
                 what: "No speeding", goals: [7, 30, 90, 365], unit: days),
        BadgeDef(id: "clean", group: .driving, title: "Clean drives", symbol: "checkmark.shield.fill",
                 what: "Drives with no risky moments", goals: [25, 100, 250, 365], unit: count("drives")),
        BadgeDef(id: "night", group: .driving, title: "Night owl, careful", symbol: "moon.stars.fill",
                 what: "Clean drives after dark", goals: [10, 50, 100, 365], unit: count("drives")),
        // Car care.
        BadgeDef(id: "oil", group: .care, title: "Oil on time", symbol: "drop.fill",
                 what: "Oil changed before it was due", goals: [1, 3, 6, 365], unit: count("changes")),
        BadgeDef(id: "tires", group: .care, title: "Tire check", symbol: "circle.circle",
                 what: "Tire pressure checked each month", goals: [3, 6, 9, 12], unit: months),
        BadgeDef(id: "rotate", group: .care, title: "Rotation on schedule", symbol: "arrow.triangle.2.circlepath",
                 what: "Tires rotated", goals: [1, 2, 3, 365], unit: count("rotations")),
        BadgeDef(id: "steady", group: .care, title: "Steady care", symbol: "calendar.badge.checkmark",
                 what: "Some service logged every month", goals: [3, 6, 9, 12], unit: months),
        BadgeDef(id: "papers", group: .care, title: "Paperwork pro", symbol: "doc.text.fill",
                 what: "Insurance and registration both current", goals: [1, 3, 6, 12], unit: months),
        BadgeDef(id: "renew", group: .care, title: "Renewed early", symbol: "arrow.clockwise.circle.fill",
                 what: "A document renewed before it ran out", goals: [1, 2, 3, 365], unit: count("times")),
        BadgeDef(id: "recalls", group: .care, title: "Recall clear", symbol: "exclamationmark.octagon.fill",
                 what: "Checked for recalls, none open", goals: [1, 3, 6, 12], unit: months),
        // Logging and milestones.
        BadgeDef(id: "first", group: .logging, title: "First fill-up or charge", symbol: "fuelpump.fill",
                 what: "Logged your first fill-up or charge", goals: [1], unit: count("")),
        BadgeDef(id: "logger", group: .logging, title: "Faithful logger", symbol: "list.bullet.rectangle.fill",
                 what: "Fill-ups and charges logged", goals: [50, 100, 250, 365], unit: count("logged")),
        BadgeDef(id: "miles", group: .logging, title: "Miles tracked", symbol: "road.lanes",
                 what: "Distance driven with GarageTracker", goals: [1609.344, 16093.44, 80467.2, 365], unit: distance),
        BadgeDef(id: "saver", group: .logging, title: "Fuel saver", symbol: "leaf.fill",
                 what: "A month 10% better than your usual economy", goals: [1, 3, 6, 12], unit: months),
        BadgeDef(id: "home", group: .logging, title: "Home charger", symbol: "powerplug.fill",
                 what: "Charges at home", goals: [20, 50, 100, 365], unit: count("charges")),
        BadgeDef(id: "history", group: .logging, title: "Full history", symbol: "books.vertical.fill",
                 what: "Service records added", goals: [10, 25, 50, 365], unit: count("records")),
        // Safety setup: one-time.
        BadgeDef(id: "contacts", group: .setup, title: "Ready for anything", symbol: "person.crop.circle.badge.checkmark",
                 what: "Emergency contacts added", goals: [1], unit: count("")),
        BadgeDef(id: "places", group: .setup, title: "Places set", symbol: "mappin.and.ellipse",
                 what: "Home and one more place saved", goals: [1], unit: count("")),
        BadgeDef(id: "checkin", group: .setup, title: "Check-in", symbol: "checkmark.circle.fill",
                 what: "Sent \"I'm OK\" after an alert", goals: [1], unit: count("")),
    ]

    // MARK: - Kept on this phone

    /// Everything badges remember, so old drives can be deleted without losing them.
    struct State: Codable {
        /// Earned level and when, per badge.
        var levels: [String: Int] = [:]
        var earnedAt: [String: Date] = [:]
        /// Badges earned but not shown yet (they wait until you're parked).
        var unseen: [String] = []
        /// Drives already counted (their ids).
        var counted: Set<String> = []
        var firstDrive: Date?
        /// When each kind of risky moment last happened.
        var lastEvent: [String: Date] = [:]
        /// Drives since each streak started (a streak needs some driving in it).
        var drivesSince: [String: Int] = [:]
        var cleanDrives = 0
        var cleanNightDrives = 0
        var firstClean: Date?
        var firstCleanNight: Date?
        var kmTracked = 0.0
        /// "Since" dates for month streaks that can lapse.
        var since: [String: Date] = [:]
        var checkedIn = false
        /// Badges already popped up once, so one that comes back (places
        /// loading after a restart) never pops up twice.
        var shown: [String]? = nil
    }

    /// Setup badges that only count while the thing is still saved.
    static let followsNow: Set<String> = ["places", "contacts"]

    /// The demo keeps its own badges, so they never mix with real ones.
    nonisolated(unsafe) static var demo = false
    private static var key: String { demo ? "badges.state.demo" : "badges.state" }

    static func load() -> State {
        guard let data = UserDefaults.standard.data(forKey: key),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return state
    }

    private static func save(_ state: State) {
        if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// "I'm OK" was sent after an alert.
    static func noteCheckIn() {
        var state = load()
        state.checkedIn = true
        save(state)
    }

    // MARK: - Working them out

    /// Look over this phone's drives, cars and setup, and record any new levels.
    /// Returns everyone's progress, newest earned first within each group.
    @MainActor @discardableResult
    /// `settled`: places and contacts have really loaded, so a badge that
    /// follows them can be taken away if they're gone.
    static func update(context: ModelContext, contacts: Int, places: [String], settled: Bool = true) -> [BadgeProgress] {
        var state = load()
        let now = Date()
        let cal = Calendar.current

        // Drives: count each one once.
        let trips = ((try? context.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.start)]))) ?? [])
            .filter { $0.end != nil }
        for trip in trips where !state.counted.contains(trip.id.uuidString) {
            state.counted.insert(trip.id.uuidString)
            state.firstDrive = min(state.firstDrive ?? trip.start, trip.start)
            state.kmTracked += trip.distanceKm
            let events: [(String, Bool)] = [
                ("eyes", trip.phoneSeconds > 0), ("stops", trip.hardBrakes > 0),
                ("starts", trip.rapidAccels > 0), ("limit", trip.speedingSeconds > 0),
            ]
            for (id, happened) in events {
                if happened {
                    state.lastEvent[id] = max(state.lastEvent[id] ?? trip.start, trip.start)
                    state.drivesSince[id] = 0
                } else {
                    state.drivesSince[id, default: 0] += 1
                }
            }
            if !events.contains(where: \.1) {
                state.cleanDrives += 1
                state.firstClean = min(state.firstClean ?? trip.start, trip.start)
                let hour = cal.component(.hour, from: trip.start)
                if hour >= 21 || hour < 5 {
                    state.cleanNightDrives += 1
                    state.firstCleanNight = min(state.firstCleanNight ?? trip.start, trip.start)
                }
            }
        }

        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        let services = cars.flatMap { $0.services ?? [] }
        let fuel = cars.flatMap { $0.fuelings ?? [] }
        let docs = cars.flatMap { $0.documents ?? [] }

        // Month streaks that can lapse: remember when they started.
        func keep(_ id: String, _ okNow: Bool) -> Double {
            if okNow {
                if state.since[id] == nil { state.since[id] = now }
            } else {
                state.since[id] = nil
            }
            guard let start = state.since[id] else { return 0 }
            return Double(cal.dateComponents([.month], from: start, to: now).month ?? 0) + (okNow ? 1 : 0)
        }

        // Value per badge, and (for count badges) when counting started, for "a year".
        var value: [String: Double] = [:]
        var startedAt: [String: Date] = [:]

        for id in ["eyes", "stops", "starts", "limit"] {
            guard let first = state.firstDrive else { value[id] = 0; continue }
            let from = max(state.lastEvent[id] ?? first, first)
            let d = Double(cal.dateComponents([.day], from: from, to: now).day ?? 0)
            // A streak has to have some driving in it: about a drive a week.
            let needed = max(3, Int(d / 7))
            value[id] = (state.drivesSince[id] ?? 0) >= needed ? d : min(d, 6)
        }
        value["clean"] = Double(state.cleanDrives); startedAt["clean"] = state.firstClean
        value["night"] = Double(state.cleanNightDrives); startedAt["night"] = state.firstCleanNight

        // Oil changed while there was still oil life left (before it was due).
        var onTime = 0
        var firstOnTime: Date?
        for car in cars {
            let oil = (car.services ?? []).filter { $0.kind.localizedCaseInsensitiveContains("oil") }.sorted { $0.date < $1.date }
            for (prev, next) in zip(oil, oil.dropFirst()) {
                var due = false
                if let a = prev.odometerKm, let b = next.odometerKm, car.oilIntervalKm > 0, b - a > car.oilIntervalKm { due = true }
                if next.date.timeIntervalSince(prev.date) > 6 * 30.4 * 86_400 { due = true }
                if !due {
                    onTime += 1
                    firstOnTime = min(firstOnTime ?? next.date, next.date)
                }
            }
        }
        value["oil"] = Double(onTime); startedAt["oil"] = firstOnTime

        // Tire pressure checked within the last month, every month.
        let tiresOK = !cars.isEmpty && cars.allSatisfy { car in
            TireChecks.lastChecked(car.id).map { now.timeIntervalSince($0) < 32 * 86_400 } ?? false
        }
        value["tires"] = keep("tires", tiresOK)

        let rotations = services.filter { $0.kind.localizedCaseInsensitiveContains("rotat") }.sorted { $0.date < $1.date }
        value["rotate"] = Double(rotations.count); startedAt["rotate"] = rotations.first?.date

        // Some service in each of the last N months, counting back from this one.
        var monthsInRow = 0
        for back in 0..<24 {
            guard let month = cal.date(byAdding: .month, value: -back, to: now) else { break }
            if services.contains(where: { cal.isDate($0.date, equalTo: month, toGranularity: .month) }) {
                monthsInRow += 1
            } else if back > 0 { break }
        }
        value["steady"] = Double(monthsInRow)

        func current(_ kind: String) -> Bool {
            docs.contains { $0.kind == kind && ($0.endDate.map { $0 > now } ?? true) && ($0.startDate.map { $0 <= now } ?? true) }
        }
        value["papers"] = keep("papers", !cars.isEmpty && current("insurance") && current("registration"))

        // A newer term that starts before the old one ran out.
        var early = 0
        var firstEarly: Date?
        for car in cars {
            let byKind = Dictionary(grouping: car.documents ?? [], by: \.kind)
            for (_, terms) in byKind {
                let sorted = terms.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
                for (old, new) in zip(sorted, sorted.dropFirst()) {
                    if let end = old.endDate, let start = new.startDate, start <= end {
                        early += 1
                        firstEarly = min(firstEarly ?? start, start)
                    }
                }
            }
        }
        value["renew"] = Double(early); startedAt["renew"] = firstEarly

        let recallsOK = !cars.isEmpty && cars.allSatisfy { car in
            guard let checked = Recalls.lastChecked(car), now.timeIntervalSince(checked) < 32 * 86_400 else { return false }
            let statuses = Recalls.statuses(for: car)
            return !Recalls.saved(for: car).contains { (statuses[$0.campaign] ?? .open) == .open }
        }
        value["recalls"] = keep("recalls", recallsOK)

        let logged = fuel.filter { $0.isFuel || $0.isCharge }.sorted { $0.date < $1.date }
        value["first"] = logged.isEmpty ? 0 : 1
        value["logger"] = Double(logged.count); startedAt["logger"] = logged.first?.date
        value["miles"] = state.kmTracked; startedAt["miles"] = state.firstDrive

        // Months where a car did 10% better than its usual economy.
        var goodMonths = 0
        for car in cars {
            guard let usual = car.averageLPer100km, usual > 0 else { continue }
            // Full tank to full tank: the fuel put in over the miles since.
            let fills = car.fillUps.filter { $0.fullTank && $0.odometerKm != nil }.sorted { $0.date < $1.date }
            var byMonth: [DateComponents: (liters: Double, km: Double)] = [:]
            for (a, b) in zip(fills, fills.dropFirst()) {
                guard let x = a.odometerKm, let y = b.odometerKm, y > x else { continue }
                let month = cal.dateComponents([.year, .month], from: b.date)
                byMonth[month, default: (0, 0)].liters += b.liters
                byMonth[month, default: (0, 0)].km += y - x
            }
            for (_, m) in byMonth where m.km > 100 && m.liters / m.km * 100 <= usual * 0.9 {
                goodMonths += 1
            }
        }
        value["saver"] = Double(goodMonths)

        let homeCharges = fuel.filter { $0.isCharge && $0.chargeSpot == "Home" }.sorted { $0.date < $1.date }
        value["home"] = Double(homeCharges.count); startedAt["home"] = homeCharges.first?.date
        let records = services.sorted { $0.date < $1.date }
        value["history"] = Double(records.count); startedAt["history"] = records.first?.date

        value["contacts"] = contacts > 0 ? 1 : 0
        let lower = places.map { $0.lowercased() }
        value["places"] = lower.contains("home") && lower.count >= 2 ? 1 : 0
        value["checkin"] = state.checkedIn ? 1 : 0

        // Levels.
        var out: [BadgeProgress] = []
        for def in all {
            let v = value[def.id] ?? 0
            var reached = 0
            for (i, goal) in def.goals.enumerated() {
                let isYear = def.goals.count == 4 && i == 3 && goal == 365
                let met: Bool
                if isYear {
                    // Count badges: kept it up (the third level) for a whole year.
                    let start = startedAt[def.id] ?? now
                    met = reached >= 3 && now.timeIntervalSince(start) >= 365 * 86_400
                } else {
                    met = v >= goal
                }
                if met { reached = i + 1 } else { break }
            }
            var had = state.levels[def.id] ?? 0
            // "Places set" and "Ready for anything" follow what's saved right
            // now: delete the places or contacts and the badge goes too.
            if settled, Self.followsNow.contains(def.id), reached < had {
                had = reached
                state.levels[def.id] = reached
                state.earnedAt[def.id] = nil
                state.unseen.removeAll { $0 == def.id }
            }
            if reached > had {
                state.levels[def.id] = reached
                state.earnedAt[def.id] = now
                let again = Self.followsNow.contains(def.id) && (state.shown ?? []).contains(def.id)
                if !again, !state.unseen.contains(def.id) { state.unseen.append(def.id) }
            }
            let level = max(had, reached)

            var toNext = 1.0
            var text = def.oneTime ? (level >= 1 ? "Earned" : "Not yet") : "All levels earned"
            if level < def.goals.count, !def.oneTime {
                let goal = def.goals[level]
                let isYear = def.goals.count == 4 && level == 3 && goal == 365
                if isYear {
                    let start = startedAt[def.id] ?? now
                    let d = now.timeIntervalSince(start) / 86_400
                    toNext = min(1, d / 365)
                    text = "\(Int(d)) of 365 days"
                } else {
                    toNext = min(1, v / goal)
                    text = "\(def.unit(min(v, goal)).components(separatedBy: " ").first ?? "") of \(def.unit(goal))"
                }
            }
            out.append(BadgeProgress(def: def, level: level, toNext: toNext, progressText: text, earnedAt: state.earnedAt[def.id]))
        }
        save(state)
        return out
    }

    // MARK: - Showing new ones

    /// Badges earned but not shown yet.
    static var unseen: [String] { load().unseen }

    static func markSeen(_ id: String) {
        var state = load()
        state.unseen.removeAll { $0 == id }
        if !(state.shown ?? []).contains(id) { state.shown = (state.shown ?? []) + [id] }
        save(state)
    }

    /// Never while driving: only once the car has been parked a few minutes.
    @MainActor static func canShowNow(drive: DriveService, lastTripEnd: Date?) -> Bool {
        guard drive.tripStart == nil else { return false }
        if let speed = drive.lastFix?.speed, speed > 3 { return false }
        if let lastTripEnd, Date().timeIntervalSince(lastTripEnd) < 3 * 60 { return false }
        return true
    }
}
