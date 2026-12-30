import CoreLocation
import Foundation
import MapKit

/// Makes a drive's line follow the roads, for Drive Replay.
///
/// GPS points are a few seconds apart, so a line straight between them cuts
/// corners. This asks Apple Maps for the driving route between spots along the
/// drive and stitches those together. Anything that looks wrong (a leg Apple
/// would route the long way round) keeps the plain GPS line, so the result is
/// never worse than before. Only the line drawn changes: the car still moves
/// along the real points, and risky moments still sit where they happened.
///
/// Finished routes are kept on this phone, so each drive is only worked out once.
enum RoadSnap {
    /// Spots this far apart (meters) or more get a route between them.
    private static let spacing: CLLocationDistance = 600
    /// At most this many routes per drive (Apple limits how many we can ask for).
    private static let maxLegs = 30

    static func cacheKey(_ drive: DayDrive) -> String {
        "\(Int(drive.start.timeIntervalSince1970))-\(drive.points.count)"
    }

    /// The road-following line, or nil if it can't be worked out (no internet,
    /// too many requests): then the plain GPS line is drawn as always.
    static func route(for drive: DayDrive) async -> [CLLocationCoordinate2D]? {
        let key = cacheKey(drive)
        if let saved = load(key) { return saved }
        let raw = drive.coordinates
        guard raw.count >= 3 else { return nil }

        // Pick spots along the drive about `spacing` apart.
        let total = zip(raw, raw.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) }
        guard total > 300 else { return nil }
        let step = max(spacing, total / Double(maxLegs))
        var picks = [0]
        var run = 0.0
        for i in 1..<raw.count {
            run += distance(raw[i - 1], raw[i])
            if run >= step || i == raw.count - 1 {
                picks.append(i)
                run = 0
            }
        }

        var line: [CLLocationCoordinate2D] = [raw[0]]
        for (a, b) in zip(picks, picks.dropFirst()) {
            let leg = Array(raw[a...b])
            let gps = zip(leg, leg.dropFirst()).reduce(0.0) { $0 + distance($1.0, $1.1) }
            if let road = try? await directions(from: raw[a], to: raw[b]),
               road.distance <= gps * 1.5 + 200 {
                line.append(contentsOf: road.coordinates.dropFirst())
            } else if Task.isCancelled {
                return nil
            } else {
                line.append(contentsOf: leg.dropFirst())
            }
        }
        guard line.count >= 2 else { return nil }
        save(line, key)
        return line
    }

    private struct Leg {
        let coordinates: [CLLocationCoordinate2D]
        let distance: CLLocationDistance
    }

    private static func directions(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async throws -> Leg {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        request.transportType = .automobile
        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw CancellationError() }
        var points = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: route.polyline.pointCount)
        route.polyline.getCoordinates(&points, range: NSRange(location: 0, length: points.count))
        return Leg(coordinates: points, distance: route.distance)
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    // MARK: - Kept on this phone

    private static var folder: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let url = caches.appendingPathComponent("RoadSnap", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func load(_ key: String) -> [CLLocationCoordinate2D]? {
        guard let url = folder?.appendingPathComponent("\(key).json"),
              let data = try? Data(contentsOf: url),
              let pairs = try? JSONDecoder().decode([[Double]].self, from: data)
        else { return nil }
        return pairs.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
    }

    private static func save(_ line: [CLLocationCoordinate2D], _ key: String) {
        guard let url = folder?.appendingPathComponent("\(key).json"),
              let data = try? JSONEncoder().encode(line.map { [$0.latitude, $0.longitude] })
        else { return }
        try? data.write(to: url, options: .atomic)
    }
}
