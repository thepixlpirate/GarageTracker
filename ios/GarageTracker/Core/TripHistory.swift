import Foundation
import SwiftData

/// How long drives (and their routes) stay on this phone. Older ones are
/// deleted on their own. Trips marked "business" for the mileage log are
/// kept, since people need those for taxes.
enum TripHistory {
    static let key = "trips.keepDays"
    /// 0 means keep everything.
    static let choices: [(days: Int, label: String)] = [
        (7, "7 days"), (30, "30 days"), (90, "90 days"), (365, "1 year"), (0, "Forever"),
    ]

    static var keepDays: Int { UserDefaults.standard.integer(forKey: key) }

    static func label(_ days: Int) -> String { choices.first { $0.days == days }?.label ?? "Forever" }

    /// Delete trips older than the setting. Safe to call any time.
    @MainActor static func prune(_ context: ModelContext) {
        let days = keepDays
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let old = (try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.start < cutoff }))) ?? []
        var removed = 0
        for trip in old where trip.purpose != "business" {
            context.delete(trip)
            removed += 1
        }
        if removed > 0 { try? context.save() }
    }
}
