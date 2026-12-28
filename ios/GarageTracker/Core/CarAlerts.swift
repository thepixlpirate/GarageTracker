import Foundation
import SwiftData
import UserNotifications

/// Car care alerts this phone shows: each kind can be turned off
/// (Settings › Notifications › Car care). Kept on this phone.
enum CarAlerts {
    enum Kind: String, CaseIterable, Identifiable {
        case recalls, engine, lowFuel, reminders, paperwork

        var id: String { rawValue }
        var key: String { "carAlerts.\(rawValue)" }

        var title: String {
            switch self {
            case .recalls: return "Safety recalls"
            case .engine: return "Check engine"
            case .lowFuel: return "Low fuel"
            case .reminders: return "Service reminders"
            case .paperwork: return "Insurance and registration"
            }
        }

        var detail: String {
            switch self {
            case .recalls: return "When a new recall is found for one of your vehicles"
            case .engine: return "When the dongle reads a new trouble code"
            case .lowFuel: return "When the dongle sees the tank under 15%"
            case .reminders: return "On the day an oil change or other job is due"
            case .paperwork: return "30 days, 7 days and the day before something runs out"
            }
        }

        var symbol: String {
            switch self {
            case .recalls: return "exclamationmark.shield.fill"
            case .engine: return "engine.combustion.fill"
            case .lowFuel: return "fuelpump.fill"
            case .reminders: return "wrench.and.screwdriver.fill"
            case .paperwork: return "doc.text.fill"
            }
        }
    }

    static func isOn(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: kind.key) as? Bool ?? true
    }

    /// Turn a kind on or off. Turning reminders or paperwork off clears what's
    /// already waiting; turning them back on sets them all up again.
    @MainActor
    static func set(_ kind: Kind, _ on: Bool, context: ModelContext) {
        UserDefaults.standard.set(on, forKey: kind.key)
        switch kind {
        case .reminders:
            let all = (try? context.fetch(FetchDescriptor<ReminderItem>())) ?? []
            for reminder in all { on ? Notifier.schedule(reminder) : Notifier.cancel(reminder) }
        case .paperwork:
            let all = (try? context.fetch(FetchDescriptor<CarDocument>())) ?? []
            for document in all { on ? Notifier.schedule(document) : Notifier.cancel(document) }
        default:
            break
        }
    }
}
