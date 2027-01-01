import CoreLocation
import Foundation

/// The one spot you pinned with the pin button on the map, like where you
/// parked. It's kept only on this phone and never shared with anyone.
struct ParkingPin: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var at: Date

    static let key = "map.parkingPin"

    init(coordinate: CLLocationCoordinate2D, at: Date = Date()) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        self.at = at
    }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    static func decode(_ data: Data) -> ParkingPin? {
        data.isEmpty ? nil : try? JSONDecoder().decode(ParkingPin.self, from: data)
    }

    static var current: ParkingPin? { decode(UserDefaults.standard.data(forKey: key) ?? Data()) }

    /// Save a new pin, or pass nil to take it off the map.
    static func save(_ pin: ParkingPin?) {
        if let pin, let data = try? JSONEncoder().encode(pin) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
