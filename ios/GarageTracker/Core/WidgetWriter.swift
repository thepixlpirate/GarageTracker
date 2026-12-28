import CoreLocation
import Foundation
import SwiftData
import WidgetKit

/// Saves what the widgets show (people, what's due, spending) where they can
/// read it, and asks them to redraw when something changed.
@MainActor
enum WidgetWriter {
    private static var last: (people: [WidgetSnapshot.Person], cars: [WidgetSnapshot.Car])?
    private static var lastParked: [WidgetSnapshot.Parked]?

    /// "4.2 mi", "350 ft", "12 km".
    private static func away(_ meters: Double) -> String {
        if Format.usesMiles {
            let miles = meters / 1609.344
            if miles < 0.1 { return "\(Int((meters * 3.28084 / 50).rounded() * 50)) ft" }
            return miles < 10 ? String(format: "%.1f mi", miles) : "\(Int(miles.rounded())) mi"
        }
        let km = meters / 1000
        if km < 0.1 { return "\(Int((meters / 10).rounded() * 10)) m" }
        return km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km"
    }

    static func update(_ app: AppModel) {
        var snapshot = WidgetSnapshot()
        snapshot.currencyCode = Units.currencyCode
        snapshot.groupName = app.isDemo ? "Rivera family" : "Family"
        let myID = app.profile?.userId
        let me: CLLocation? = CLLocationManager().location ?? app.live.people.first { $0.driver.userId == myID }
            .map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }

        snapshot.people = app.live.people.map { person in
            WidgetSnapshot.Person(
                id: person.driver.userId,
                name: person.driver.name,
                colorHex: person.driver.markerColor,
                status: status(person),
                battery: person.batteryPct.map { Int($0) },
                updated: person.timestamp,
                isMe: person.driver.userId == myID,
                distance: person.driver.userId == myID ? nil : me.map {
                    away($0.distance(from: CLLocation(latitude: person.latitude, longitude: person.longitude)))
                }
            )
        }
        .sorted { !$0.isMe && $1.isMe }

        let cars = (try? app.store.mainContext.fetch(FetchDescriptor<Car>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        snapshot.cars = cars.map { car in
            let spent = CostBook.spends([car]).filter { $0.date >= monthStart }.reduce(0) { $0 + $1.amount }
            return WidgetSnapshot.Car(
                id: car.id.uuidString,
                title: car.title,
                subtitle: car.subtitle,
                odometer: car.odometerKm > 0 ? Format.distance(km: car.odometerKm) : nil,
                due: car.mostUrgent.map { due(of: $0, car: car) },
                overdue: car.overdueCount,
                spentThisMonth: spent
            )
        }
        snapshot.spentThisMonth = snapshot.cars.reduce(0) { $0 + $1.spentThisMonth }
        snapshot.parked = cars.compactMap { car -> WidgetSnapshot.Parked? in
            guard let lat = car.parkedLatitude, let lon = car.parkedLongitude, let at = car.parkedAt else { return nil }
            return WidgetSnapshot.Parked(carId: car.id.uuidString, carTitle: car.title,
                                         place: parkedPlace(lat: lat, lon: lon, places: app.places), since: at)
        }
        .sorted { $0.since > $1.since }
        snapshot.save()

        if last?.people != snapshot.people || last?.cars != snapshot.cars || lastParked != snapshot.parked {
            last = (snapshot.people, snapshot.cars)
            lastParked = snapshot.parked
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private static func due(of reminder: ReminderItem, car: Car) -> WidgetSnapshot.Due {
        let kind = reminder.catalog
        let status = reminder.status(odometerKm: car.odometerKm)
        return WidgetSnapshot.Due(
            title: reminder.title,
            code: kind.code,
            symbol: kind.symbol,
            colorHex: kind.color.hexString,
            text: reminder.nextText(odometerKm: car.odometerKm),
            life: reminder.lifeLeft(odometerKm: car.odometerKm),
            status: status == .overdue ? "overdue" : status == .soon ? "soon" : "good"
        )
    }

    /// "At Home", a street, or "Parked spot" until the street is looked up.
    private static func parkedPlace(lat: Double, lon: Double, places: [Place]) -> String {
        let spot = CLLocation(latitude: lat, longitude: lon)
        if let place = places.first(where: { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: spot) <= Double(max($0.radiusM, 75)) }) {
            return "At \(place.name)"
        }
        let key = String(format: "parked.addr.%.4f,%.4f", lat, lon)
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        Task {
            if let line = await SafetyCenter.addressLine(for: spot) {
                UserDefaults.standard.set(line.split(separator: ",").first.map(String.init) ?? line, forKey: key)
            }
        }
        return "Parked spot"
    }

    private static func status(_ person: LivePerson) -> String {
        if let note = person.privacyNote { return note }
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        if live, let speed = person.speedKmh {
            switch person.movement {
            case .driving: return "Driving · \(Format.speed(kmh: speed))"
            case .moving: return "On the move · \(Format.speed(kmh: speed))"
            case .walking: return "Walking"
            case .still: break
            }
        }
        if let place = person.atPlace { return "At \(place)" }
        return live ? "Out and about" : "Seen \(Format.ago(person.timestamp))"
    }
}
