import CoreLocation
import Foundation
import SwiftData

/// No OBD2 plug-in? Add the miles you drive (from your phone's location) to
/// the car you usually drive, so oil change and service reminders stay right
/// without typing in the mileage. Only counts movement at car speeds, so
/// walking and most bike rides don't count. Off when a plug-in is recording.
@MainActor
enum PhoneMiles {
    /// The car's id, or "" for off. Unset means "the only car, if there's one".
    static let carKey = "phoneMiles.car"
    private static let pendingKey = "phoneMiles.pendingKm"
    private static var last: CLLocation?

    /// Which car gets the miles right now.
    static func car(in cars: [Car]) -> Car? {
        let saved = UserDefaults.standard.string(forKey: carKey)
        if saved == "" { return nil }
        if let saved, let match = cars.first(where: { $0.id.uuidString == saved }) { return match }
        return cars.count == 1 ? cars.first : nil
    }

    static func note(_ location: CLLocation, drive: DriveService, context: ModelContext) {
        defer { last = location }
        guard let last, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 65 else { return }
        // A drive the plug-in is recording updates the car itself.
        if drive.tripStart != nil { return }
        let seconds = location.timestamp.timeIntervalSince(last.timestamp)
        guard seconds > 0, seconds < 180 else { return }
        let meters = location.distance(from: last)
        // About 15 mph or faster between the two points: driving.
        guard meters / seconds >= 6.7 else { return }
        let defaults = UserDefaults.standard
        let pending = defaults.double(forKey: pendingKey) + meters / 1000
        // Save up a mile or so at a time.
        guard pending >= 1.6 else { defaults.set(pending, forKey: pendingKey); return }
        defaults.set(0, forKey: pendingKey)
        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        guard let car = car(in: cars), car.odometerKm > 0, car.obdPeripheralID == nil else { return }
        car.noteOdometer(car.odometerKm + pending)
        try? context.save()
    }
}
