import CoreLocation
import Foundation
import MapKit

/// "Home in 12 min" for someone who's driving: which saved place they seem
/// to be heading to (from the way they're moving), and how long Apple Maps
/// says it'll take. Worked out on this phone; nothing is shared.
@MainActor @Observable
final class DriveETA {
    static let shared = DriveETA()

    struct Guess: Equatable {
        let place: String
        let arrives: Date
        var text: String {
            let minutes = max(1, Int((arrives.timeIntervalSinceNow / 60).rounded()))
            return minutes >= 60 ? "\(place) in \(minutes / 60) hr \(minutes % 60) min" : "\(place) in \(minutes) min"
        }
    }

    private(set) var guesses: [Int: Guess] = [:]
    @ObservationIgnored private var trail: [Int: CLLocation] = [:]
    @ObservationIgnored private var asked: [Int: (place: Int, at: Date)] = [:]

    func text(for person: Int) -> String? {
        guard let guess = guesses[person], guess.arrives > Date().addingTimeInterval(-60) else { return nil }
        return guess.text
    }

    func update(people: [LivePerson], places: [Place]) {
        let now = Date()
        for person in people {
            let id = person.driver.userId
            let here = CLLocation(latitude: person.latitude, longitude: person.longitude)
            let driving = now.timeIntervalSince(person.timestamp) < 300 && (person.speedKmh ?? 0) >= 15
                && !person.isApproximate && !person.isPaused
            guard driving else {
                guesses[id] = nil
                asked[id] = nil
                trail[id] = here
                continue
            }
            guard let before = trail[id] else { trail[id] = here; continue }
            let moved = here.distance(from: before)
            guard moved > 150 else { continue }
            trail[id] = here
            let heading = Self.bearing(from: before.coordinate, to: here.coordinate)
            // Saved places ahead of them (within 40° of the way they're going).
            let ahead = places.compactMap { place -> (Place, CLLocationDistance)? in
                let spot = CLLocation(latitude: place.latitude, longitude: place.longitude)
                let distance = here.distance(from: spot)
                guard distance > Double(max(place.radiusM, 150)), distance < 120_000 else { return nil }
                var diff = abs(Self.bearing(from: here.coordinate, to: spot.coordinate) - heading)
                if diff > 180 { diff = 360 - diff }
                return diff < 40 ? (place, distance) : nil
            }
            let home = ahead.first { $0.0.name.lowercased().contains("home") }
            guard let target = home ?? ahead.min(by: { $0.1 < $1.1 }) else { guesses[id] = nil; continue }
            // Ask Apple Maps at most every 2 minutes per person, or when the place changes.
            if let last = asked[id], last.place == target.0.id, now.timeIntervalSince(last.at) < 120 { continue }
            asked[id] = (target.0.id, now)
            Task { await self.ask(id, from: here.coordinate, to: target.0) }
        }
        let current = Set(people.map(\.driver.userId))
        for id in guesses.keys where !current.contains(id) { guesses[id] = nil }
    }

    private func ask(_ id: Int, from: CLLocationCoordinate2D, to place: Place) async {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: place.latitude, longitude: place.longitude)))
        request.transportType = .automobile
        guard let eta = try? await MKDirections(request: request).calculateETA() else { return }
        guesses[id] = Guess(place: place.name, arrives: Date().addingTimeInterval(eta.expectedTravelTime))
    }

    private static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}
