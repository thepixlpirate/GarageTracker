import Foundation
import SwiftData

/// The server keeping a copy while iCloud runs the family.
///
/// Each phone sends only its own things: its location (TrackingService), its
/// drives (AppModel.upload), its garage (GarageSync). Places belong to the
/// whole group, so every phone keeps the server's places matched to the
/// group's (matching by name and spot, so two phones never add the same
/// place twice). What's added or changed on the website comes back: new
/// places go into the iCloud group, and new service records and fill-ups for
/// a vehicle come into this phone's garage.
@MainActor
enum ServerCopy {
    // MARK: - Drives sent

    private static let tripsKey = "serverCopy.trips"

    static var sentTrips: Set<String> { Set(UserDefaults.standard.stringArray(forKey: tripsKey) ?? []) }

    static func markSent(_ id: String) {
        var sent = sentTrips
        sent.insert(id)
        // Drives are kept on the phone about a month, so this stays small.
        UserDefaults.standard.set(Array(sent.suffix(2000)), forKey: tripsKey)
    }

    // MARK: - Places

    /// iCloud place id → server place id, and what each looked like when they last matched.
    private struct Link: Codable {
        var serverId: Int
        var lastSeen: String
    }

    private static let placesKey = "serverCopy.places"

    private static func links() -> [String: Link] {
        guard let data = UserDefaults.standard.data(forKey: placesKey),
              let saved = try? JSONDecoder().decode([String: Link].self, from: data) else { return [:] }
        return saved
    }

    private static func save(_ links: [String: Link]) {
        if let data = try? JSONEncoder().encode(links) { UserDefaults.standard.set(data, forKey: placesKey) }
    }

    /// What a place looks like, to tell if it changed.
    private static func look(_ p: Place) -> String {
        [p.name, String(format: "%.5f,%.5f", p.latitude, p.longitude), "\(p.radiusM)", "\(p.notify)",
         p.alertDays ?? "", p.alertStartMin.map(String.init) ?? "", p.alertEndMin.map(String.init) ?? ""].joined(separator: "|")
    }

    private static func same(_ a: Place, _ b: Place) -> Bool {
        a.name.caseInsensitiveCompare(b.name) == .orderedSame
            && abs(a.latitude - b.latitude) < 0.0006 && abs(a.longitude - b.longitude) < 0.0006
    }

    private static func body(_ p: Place) -> [String: Any?] {
        ["name": p.name, "latitude": p.latitude, "longitude": p.longitude, "radius_m": p.radiusM,
         "notify": p.notify, "alert_days": p.alertDays, "alert_start_min": p.alertStartMin, "alert_end_min": p.alertEndMin]
    }

    /// Keep the server's places and the iCloud group's places the same.
    static func syncPlaces(app: AppModel, client: APIClient) async {
        guard let server: [Place] = try? await client.get("/api/places") else { return }
        var links = links()
        let group = app.places
        var groupChanged = false

        // The group's places: match up, send new ones and changes.
        for place in group {
            let key = String(place.id)
            if var link = links[key], let there = server.first(where: { $0.id == link.serverId }) {
                if look(place) != link.lastSeen {
                    // Changed in the app: send it.
                    let _: Place? = try? await client.send("PUT", "/api/places/\(there.id)", body: body(place))
                    link.lastSeen = look(place)
                    links[key] = link
                } else if look(there) != link.lastSeen {
                    // Changed on the website: bring it into the group.
                    var changed = there
                    changed.id = place.id
                    if (try? await app.cloud.savePlace(changed)) != nil {
                        link.lastSeen = look(there)
                        links[key] = link
                        groupChanged = true
                    }
                }
            } else if links[key] != nil {
                // Deleted on the website: delete it from the group too.
                try? await app.cloud.deletePlace(place)
                links[key] = nil
                groupChanged = true
            } else if let there = server.first(where: { same($0, place) }) {
                links[key] = Link(serverId: there.id, lastSeen: look(place))
            } else if let made: Place = try? await client.send("POST", "/api/places", body: body(place)) {
                links[key] = Link(serverId: made.id, lastSeen: look(place))
            }
        }

        // Deleted in the app: delete it on the server too.
        let groupKeys = Set(group.map { String($0.id) })
        for (key, link) in links where !groupKeys.contains(key) {
            try? await client.sendNoContent("DELETE", "/api/places/\(link.serverId)")
            links[key] = nil
        }

        // Added on the website: add it to the group.
        let known = Set(links.values.map(\.serverId))
        for there in server where !known.contains(there.id) && !group.contains(where: { same($0, there) }) {
            var fresh = there
            fresh.id = 0
            if (try? await app.cloud.savePlace(fresh)) != nil { groupChanged = true }
        }
        save(links)
        if groupChanged { app.reloadCloudPlaces() }
    }

    // MARK: - Garage from the website

    private struct VisitList: Decodable { let visits: [Visit] }
    private struct Visit: Decodable {
        let id: Int
        let date: String
        let odometerKm: FlexNumber?
        let notes: String?
        let totalCost: FlexNumber?
        let calculatedTotalCost: FlexNumber?
        let lineItems: [Line]?
        struct Line: Decodable {
            let description: String?
            let maintenanceType: String?
            enum CodingKeys: String, CodingKey {
                case description
                case maintenanceType = "maintenance_type"
            }
        }
        enum CodingKeys: String, CodingKey {
            case id, date, notes
            case odometerKm = "odometer_km"
            case totalCost = "total_cost"
            case calculatedTotalCost = "calculated_total_cost"
            case lineItems = "line_items"
        }
    }

    private struct FuelList: Decodable { let records: [Fill] }
    private struct Fill: Decodable {
        let id: Int
        let date: String
        let odometerKm: FlexNumber?
        let liters: FlexNumber?
        let kwh: FlexNumber?
        let cost: FlexNumber?
        let isFullTank: Bool?
        let notes: String?
        enum CodingKeys: String, CodingKey {
            case id, date, liters, kwh, cost, notes
            case odometerKm = "odometer_km"
            case isFullTank = "is_full_tank"
        }
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func date(_ text: String) -> Date {
        day.date(from: String(text.prefix(10))) ?? ServerDates.parse(text) ?? Date()
    }

    /// What changed on the website comes into this phone's garage: new
    /// service records and fill-ups, ones deleted there, and vehicles deleted
    /// there. What's still waiting to go up from the phone always wins. At
    /// most every minute unless forced.
    static func pullGarage(client: APIClient, context: ModelContext, force: Bool = false, cloud: CloudFamily? = nil) async {
        let last = UserDefaults.standard.object(forKey: "serverCopy.pulled") as? Date ?? .distantPast
        guard force || Date().timeIntervalSince(last) > 60 else { return }
        UserDefaults.standard.set(Date(), forKey: "serverCopy.pulled")
        let pendingDeletes = Set(UserDefaults.standard.stringArray(forKey: "sync.deletes") ?? [])
        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        for car in cars {
            guard let vin = car.serverVIN, vin.count == 17 else { continue }
            let haveVisits = Set((car.services ?? []).compactMap(\.serverID))
            let visits: VisitList?
            do {
                visits = try await client.get("/api/vehicles/\(vin)/service-visits?limit=500")
            } catch let error as APIError where error.status == 404 {
                // Deleted on the website: it leaves this phone too (not one
                // someone shared with you; that's handled with the shares).
                if !car.isSharedWithMe {
                    for item in car.reminders ?? [] { Notifier.cancel(item) }
                    for doc in car.documents ?? [] { Notifier.cancel(doc) }
                    if let zone = car.shareZone, let cloud { await CarShares.deleted(car.id, zone: zone, cloud: cloud) }
                    context.delete(car)
                }
                continue
            } catch {
                visits = nil
            }
            if let list = visits {
                // Deleted on the website: delete here too.
                let there = Set(list.visits.map(\.id))
                for entry in car.services ?? [] where !entry.needsSync {
                    if let id = entry.serverID, !there.contains(id) { context.delete(entry) }
                }
                for visit in list.visits where !haveVisits.contains(visit.id)
                    && !pendingDeletes.contains("/api/vehicles/\(vin)/service-visits/\(visit.id)") {
                    let line = visit.lineItems?.first
                    let kind = ServiceCatalog.find(code: line?.maintenanceType ?? "", name: line?.description ?? "")
                    let name = (line?.description?.isEmpty == false ? line?.description : nil) ?? kind.name
                    let entry = ServiceEntry(date: date(visit.date), kind: name, odometerKm: visit.odometerKm?.value,
                                             cost: (visit.totalCost ?? visit.calculatedTotalCost)?.value, notes: visit.notes ?? "")
                    entry.code = kind.code
                    entry.serverID = visit.id
                    entry.needsSync = false
                    entry.car = car
                    context.insert(entry)
                }
            }
            let haveFills = Set((car.fuelings ?? []).compactMap(\.serverID))
            if let list: FuelList = try? await client.get("/api/vehicles/\(vin)/fuel?limit=500") {
                let there = Set(list.records.map(\.id))
                for entry in car.fuelings ?? [] where !entry.needsSync && entry.isFuel {
                    if let id = entry.serverID, !there.contains(id) { context.delete(entry) }
                }
                for fill in list.records where !haveFills.contains(fill.id)
                    && !pendingDeletes.contains("/api/vehicles/\(vin)/fuel/\(fill.id)") {
                    let entry = FuelEntry(date: date(fill.date), liters: fill.liters?.value ?? 0, totalCost: fill.cost?.value,
                                          odometerKm: fill.odometerKm?.value, fullTank: fill.isFullTank ?? true)
                    if let kwh = fill.kwh?.value, kwh > 0, (fill.liters?.value ?? 0) == 0 {
                        entry.kind = "charge"
                        entry.kWh = kwh
                    } else {
                        entry.kind = "fuel"
                    }
                    entry.notes = fill.notes ?? ""
                    entry.serverID = fill.id
                    entry.needsSync = false
                    entry.car = car
                    context.insert(entry)
                }
            }
        }
        try? context.save()
    }
}

/// Places saved with no iCloud group or server yet: kept on this phone (with
/// negative ids), and moved up as soon as iCloud or a server is there.
enum PhonePlaces {
    private static let key = "phone.places"

    static var all: [Place] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([Place].self, from: data) else { return [] }
        return saved
    }

    static func save(_ place: Place) {
        var list = all
        var copy = place
        if copy.id >= 0 { copy.id = (list.map(\.id).min() ?? 0) - 1 }
        if let i = list.firstIndex(where: { $0.id == copy.id }) { list[i] = copy } else { list.append(copy) }
        write(list)
    }

    static func remove(_ place: Place) {
        write(all.filter { $0.id != place.id })
    }

    private static func write(_ list: [Place]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
    }
}
