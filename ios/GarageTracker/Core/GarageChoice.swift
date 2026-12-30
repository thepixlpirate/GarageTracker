import Foundation
import SwiftData

/// The first time a phone with its own garage meets a server that already has
/// vehicles: keep the phone's, or the server's? Asked once per server.
///
/// - Phone: your vehicles on the server are replaced by the phone's (with
///   their service records, fill-ups and charges). Other family members'
///   vehicles are never touched (the server won't let you delete them anyway).
/// - Server: the phone's vehicles are replaced by the server's, records and
///   all. The phone's garage is saved first, and can be brought back from
///   Settings for 30 days.
struct GarageQuestion: Identifiable {
    let id = UUID()
    let phoneCars: Int
    let phoneRecords: Int
    let serverVehicles: [GarageVehicle]
    var serverRecords: Int { serverVehicles.reduce(0) { $0 + $1.totalServiceRecords + $1.totalFuelRecords } }
}

@MainActor
enum GarageChoice {
    private static func key(_ app: AppModel) -> String { "garage.choice.\(app.serverURL?.host ?? "server")" }

    /// Answered (or nothing to ask) for this server.
    static func decided(_ app: AppModel) -> Bool { UserDefaults.standard.bool(forKey: key(app)) }

    private static func markDecided(_ app: AppModel) { UserDefaults.standard.set(true, forKey: key(app)) }

    private static func phoneCars(_ context: ModelContext) -> [Car] {
        ((try? context.fetch(FetchDescriptor<Car>())) ?? []).filter { !$0.vin.hasPrefix("DEMO") && !$0.isSharedWithMe }
    }

    /// Your own vehicles on the server: ones not shown with someone else.
    private static func mine(_ vehicles: [GarageVehicle], me: Int?) -> [GarageVehicle] {
        vehicles.filter { ($0.personUserId == nil || $0.personUserId == me) && !$0.sharedWithMe }
    }

    /// Ask, or settle it quietly when only one side has vehicles.
    static func check(app: AppModel, client: APIClient) async {
        guard !decided(app), !app.isDemo, app.garageQuestion == nil else { return }
        let context = app.localStore.mainContext
        let cars = phoneCars(context)
        let me = (try? await client.get("/api/profile/me") as Profile)?.userId
        let theirs = mine(app.vehicles, me: me)
        let linked = Set(cars.compactMap(\.serverVIN))
        if theirs.contains(where: { linked.contains($0.vin) }) {
            markDecided(app) // Already joined up from before.
            return
        }
        if cars.isEmpty || theirs.isEmpty {
            // Only one side has a garage: nothing to choose.
            markDecided(app)
            if !cars.isEmpty { await sendPhone(cars, client: client, context: context) }
            return
        }
        let records = cars.reduce(0) { $0 + ($1.services?.count ?? 0) + ($1.fuelings?.count ?? 0) }
        app.garageQuestion = GarageQuestion(phoneCars: cars.count, phoneRecords: records, serverVehicles: theirs)
    }

    /// Keep the phone's garage: replace your vehicles on the server with it.
    static func usePhone(app: AppModel, question: GarageQuestion) async -> String? {
        guard let client = app.client else { return "Your server isn't connected." }
        var kept = 0
        for vehicle in question.serverVehicles {
            do {
                try await client.sendNoContent("DELETE", "/api/vehicles/\(vehicle.vin)")
            } catch let error as APIError where error.status == 403 {
                kept += 1 // Not yours to delete: left alone.
            } catch let error as APIError where error.status == 404 {
                // Already gone.
            } catch {
                return "Your server couldn't be reached. Nothing was changed on this phone; try again in a moment."
            }
        }
        let context = app.localStore.mainContext
        await sendPhone(phoneCars(context), client: client, context: context)
        markDecided(app)
        app.garageQuestion = nil
        await app.refresh()
        return kept > 0 ? "\(kept) vehicle\(kept == 1 ? "" : "s") on the server belonged to someone else and stayed." : nil
    }

    /// Keep the server's garage: back up and replace this phone's.
    static func useServer(app: AppModel, question: GarageQuestion) async -> String? {
        guard let client = app.client else { return "Your server isn't connected." }
        let context = app.localStore.mainContext
        let cars = phoneCars(context)
        GarageBackup.save(cars)
        for car in cars {
            // Drives stay: they're your history, not the vehicle's.
            for trip in car.trips ?? [] { trip.car = nil }
            for reminder in car.reminders ?? [] { Notifier.cancel(reminder) }
            for doc in car.documents ?? [] { Notifier.cancel(doc) }
            context.delete(car)
        }
        try? context.save()
        UserDefaults.standard.removeObject(forKey: "garage.imported")
        for vehicle in question.serverVehicles {
            let car = Car(name: vehicle.nickname ?? "", year: vehicle.year, make: vehicle.make ?? "", model: vehicle.model ?? "",
                          vin: vehicle.vin, vehicleType: vehicle.vehicleType ?? "Car")
            car.serverVIN = vehicle.vin
            car.personUserId = vehicle.personUserId
            if let km = vehicle.latestOdometerKm?.value, km > 0 { car.noteOdometer(km) }
            if let path = vehicle.mainPhotoUrl { car.photo = try? await client.data(path) }
            context.insert(car)
        }
        try? context.save()
        UserDefaults.standard.set(question.serverVehicles.map(\.vin), forKey: "garage.imported")
        // Their service records and fill-ups come down now.
        UserDefaults.standard.removeObject(forKey: "serverCopy.pulled")
        await ServerCopy.pullGarage(client: client, context: context)
        markDecided(app)
        app.garageQuestion = nil
        return nil
    }

    /// Put the phone's vehicles on the server (joined to them from now on).
    private static func sendPhone(_ cars: [Car], client: APIClient, context: ModelContext) async {
        let known = ["Car", "Truck", "SUV", "Motorcycle", "ATV", "RV"]
        struct Made: Decodable { let vin: String }
        for car in cars where car.serverVIN == nil {
            let vin = car.vin.uppercased()
            var body: [String: Any?] = [
                "nickname": car.title.isEmpty ? "My vehicle" : String(car.title.prefix(100)),
                "year": car.year, "make": car.make.isEmpty ? nil : car.make, "model": car.model.isEmpty ? nil : car.model,
                "vehicle_type": known.contains(car.vehicleType) ? car.vehicleType : "Car",
                "license_plate": car.plate.isEmpty ? nil : car.plate,
            ]
            if vin.count == 17 { body["vin"] = vin } else { body["identifier_type"] = "none" }
            var made: Made? = try? await client.send("POST", "/api/vehicles", body: body)
            if made == nil, vin.count == 17 {
                // A VIN the server won't take: add it without one.
                body["vin"] = nil
                body["identifier_type"] = "none"
                made = try? await client.send("POST", "/api/vehicles", body: body)
            }
            guard let made else { continue }
            car.serverVIN = made.vin
            for entry in car.services ?? [] { entry.serverID = nil; entry.needsSync = true }
            for entry in car.fuelings ?? [] where entry.isFuel { entry.serverID = nil; entry.needsSync = true }
        }
        try? context.save()
        await GarageSync.run(client: client, context: context, force: true)
    }
}

/// The phone's garage as it was before the server's replaced it, kept 30 days.
enum GarageBackup {
    struct Snapshot: Codable {
        var savedAt: Date
        var cars: [CarCopy]
    }

    struct CarCopy: Codable {
        var name, make, model, trim, vin, plate, vehicleType, fuelType, engine: String
        var year: Int?
        var odometerKm: Double
        var oilIntervalKm: Double
        var powertrain: String
        var batteryKWh: Double?
        var photo: Data?
        var services: [ServiceCopy]
        var fills: [FillCopy]
        var documents: [DocCopy]
    }

    struct ServiceCopy: Codable {
        var date: Date
        var kind, code, category, shop, notes: String
        var odometerKm, cost: Double?
        var lineItems: Data?
    }

    struct FillCopy: Codable {
        var date: Date
        var liters: Double
        var totalCost, odometerKm: Double?
        var fullTank: Bool
        var station, kind, notes, chargeSpot: String
        var kWh: Double
        var batteryFrom, batteryTo, chargeMinutes: Int?
    }

    struct DocCopy: Codable {
        var kind, provider, number, notes: String
        var cost: Double?
        var startDate, endDate: Date?
    }

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("garage-backup.json")
    }

    /// A backup that can still be brought back (within 30 days).
    static var available: Snapshot? {
        guard let data = try? Data(contentsOf: file),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        guard Date().timeIntervalSince(snap.savedAt) < 30 * 86_400 else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return snap
    }

    static func save(_ cars: [Car]) {
        let snap = Snapshot(savedAt: Date(), cars: cars.map { car in
            CarCopy(name: car.name, make: car.make, model: car.model, trim: car.trim, vin: car.vin, plate: car.plate,
                    vehicleType: car.vehicleType, fuelType: car.fuelType, engine: car.engine, year: car.year,
                    odometerKm: car.odometerKm, oilIntervalKm: car.oilIntervalKm, powertrain: car.powertrain,
                    batteryKWh: car.batteryKWh, photo: car.photo,
                    services: (car.services ?? []).map {
                        ServiceCopy(date: $0.date, kind: $0.kind, code: $0.code, category: $0.category, shop: $0.shop,
                                    notes: $0.notes, odometerKm: $0.odometerKm, cost: $0.cost, lineItems: $0.lineItemsData)
                    },
                    fills: (car.fuelings ?? []).map {
                        FillCopy(date: $0.date, liters: $0.liters, totalCost: $0.totalCost, odometerKm: $0.odometerKm,
                                 fullTank: $0.fullTank, station: $0.station, kind: $0.kind, notes: $0.notes,
                                 chargeSpot: $0.chargeSpot, kWh: $0.kWh, batteryFrom: $0.batteryFrom,
                                 batteryTo: $0.batteryTo, chargeMinutes: $0.chargeMinutes)
                    },
                    documents: (car.documents ?? []).map {
                        DocCopy(kind: $0.kind, provider: $0.provider, number: $0.number, notes: $0.notes,
                                cost: $0.cost, startDate: $0.startDate, endDate: $0.endDate)
                    })
        })
        if let data = try? JSONEncoder().encode(snap) { try? data.write(to: file, options: .atomic) }
    }

    /// Bring the saved vehicles back, next to what's in the garage now.
    @MainActor static func restore(into context: ModelContext) -> Int {
        guard let snap = available else { return 0 }
        for saved in snap.cars {
            let car = Car(name: saved.name, year: saved.year, make: saved.make, model: saved.model, vin: saved.vin, vehicleType: saved.vehicleType)
            car.trim = saved.trim
            car.plate = saved.plate
            car.fuelType = saved.fuelType
            car.engine = saved.engine
            car.odometerKm = saved.odometerKm
            car.oilIntervalKm = saved.oilIntervalKm
            car.powertrain = saved.powertrain
            car.batteryKWh = saved.batteryKWh
            car.photo = saved.photo
            context.insert(car)
            for s in saved.services {
                let entry = ServiceEntry(date: s.date, kind: s.kind, odometerKm: s.odometerKm, cost: s.cost, shop: s.shop, notes: s.notes)
                entry.code = s.code
                entry.category = s.category
                entry.lineItemsData = s.lineItems
                entry.car = car
                context.insert(entry)
            }
            for f in saved.fills {
                let entry = FuelEntry(date: f.date, liters: f.liters, totalCost: f.totalCost, odometerKm: f.odometerKm,
                                      fullTank: f.fullTank, station: f.station)
                entry.kind = f.kind
                entry.notes = f.notes
                entry.chargeSpot = f.chargeSpot
                entry.kWh = f.kWh
                entry.batteryFrom = f.batteryFrom
                entry.batteryTo = f.batteryTo
                entry.chargeMinutes = f.chargeMinutes
                entry.car = car
                context.insert(entry)
            }
            for d in saved.documents {
                let doc = CarDocument(kind: d.kind)
                doc.provider = d.provider
                doc.number = d.number
                doc.notes = d.notes
                doc.cost = d.cost
                doc.startDate = d.startDate
                doc.endDate = d.endDate
                doc.car = car
                context.insert(doc)
            }
        }
        try? context.save()
        try? FileManager.default.removeItem(at: file)
        return snap.cars.count
    }
}
