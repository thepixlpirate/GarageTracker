import Foundation

/// Remembers when this phone first saw each person charging, so the battery
/// bubble can say "Charging for 25 min". Kept on this phone.
enum ChargeWatch {
    private static func key(_ userId: Int) -> String { "charging.since.\(userId)" }

    static func since(_ userId: Int) -> Date? {
        UserDefaults.standard.object(forKey: key(userId)) as? Date
    }

    /// Called whenever new locations arrive (never while drawing the screen).
    static func note(_ people: [LivePerson]) {
        let defaults = UserDefaults.standard
        for person in people {
            let k = key(person.driver.userId)
            if person.charging == true {
                if defaults.object(forKey: k) == nil { defaults.set(person.timestamp, forKey: k) }
            } else if defaults.object(forKey: k) != nil {
                defaults.removeObject(forKey: k)
            }
        }
    }
}
