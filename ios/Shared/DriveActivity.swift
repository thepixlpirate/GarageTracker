import ActivityKit
import Foundation

/// A family member's drive, live on the Lock Screen and in the Dynamic Island.
struct DriveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Speed in the person's chosen units, already rounded.
        var speed: Int
        var speedUnit: String
        /// "On Keystone Ave" or "Near Broad Ripple"
        var whereText: String
        var startedAt: Date
        var batteryPct: Int?
        /// The last drive event worth knowing ("Speeding", "Phone use"), if any.
        var alert: String?
    }

    let userId: Int
    let name: String
    let colorHex: String?

    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}
