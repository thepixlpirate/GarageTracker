import CoreLocation
import Foundation
import UserNotifications

/// Tire pressure: when each vehicle was last checked, a reminder on the 1st
/// of each month, and a heads-up before a cold snap (tires lose about 1 PSI
/// for every 10°F drop).
enum TireChecks {
    static let monthlyKey = "tires.monthly"
    static let coldKey = "tires.cold"
    private static let coldCheckedKey = "tires.coldChecked"

    static var monthlyOn: Bool { UserDefaults.standard.object(forKey: monthlyKey) as? Bool ?? true }
    static var coldOn: Bool { UserDefaults.standard.object(forKey: coldKey) as? Bool ?? true }

    static func lastChecked(_ carId: UUID) -> Date? {
        UserDefaults.standard.object(forKey: "tires.checked.\(carId.uuidString)") as? Date
    }

    static func markChecked(_ carId: UUID) {
        UserDefaults.standard.set(Date(), forKey: "tires.checked.\(carId.uuidString)")
    }

    /// The monthly reminder (or none, if it's off).
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["tires-monthly"])
        guard monthlyOn else { return }
        let content = UNMutableNotificationContent()
        content.title = "Check your tire pressure"
        content.body = "A quick monthly check keeps tires lasting longer and saves gas. Tap to mark it done."
        content.sound = .default
        content.userInfo = ["url": "garagetracker://garage"]
        var parts = DateComponents()
        parts.day = 1
        parts.hour = 9
        parts.minute = 30
        center.add(UNNotificationRequest(identifier: "tires-monthly", content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)))
    }

    /// Once a day: is tonight going to be much colder than last night?
    /// Only a rough spot (about 7 miles) is used to look up the forecast.
    static func checkCold(near location: CLLocation?) async {
        guard coldOn, let location else { return }
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: coldCheckedKey) as? Date, Calendar.current.isDateInToday(last) { return }
        defaults.set(Date(), forKey: coldCheckedKey)
        let lat = (location.coordinate.latitude * 10).rounded() / 10
        let lon = (location.coordinate.longitude * 10).rounded() / 10
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&daily=temperature_2m_min&temperature_unit=fahrenheit&past_days=1&forecast_days=2&timezone=auto"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let daily = object["daily"] as? [String: Any],
              let lows = daily["temperature_2m_min"] as? [Double], lows.count >= 3
        else { return }
        // [yesterday, today, tomorrow]
        let drop = lows[0] - min(lows[1], lows[2])
        guard drop >= 15 else { return }
        let coldest = Int(min(lows[1], lows[2]).rounded())
        let shown = Units.fahrenheit ? "\(coldest)°F" : "\(Int(((Double(coldest) - 32) * 5 / 9).rounded()))°C"
        Notifier.now(id: "tires-cold-\(Int(Date().timeIntervalSince1970 / 86400))",
                     title: "Cold night ahead: check your tires",
                     body: "It's dropping to about \(shown). Tires lose pressure in the cold, so give them a quick check.",
                     sound: AlertSounds.sound(for: .carCare))
    }
}

/// Battery saver: when this phone is about to die (10%), it sends the family
/// its last spot with a low-battery alert.
enum BatterySaver {
    static let key = "battery.saver"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}
