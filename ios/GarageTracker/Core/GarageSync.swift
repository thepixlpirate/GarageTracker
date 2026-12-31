import Foundation
import UIKit
import SwiftData

/// Sends services and fill-ups logged on this phone to the family server, for
/// vehicles joined to a server vehicle. Then the website shows the same
/// history, costs and reminders. Each record is sent once and updated when
/// it's changed; a deleted record is deleted there too.
@MainActor
enum GarageSync {
    private struct Saved: Decodable { let id: Int }
    private static var lastRun = Date.distantPast
    private static var running = false
    private static let deletesKey = "sync.deletes"

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Mark a record as needing to be sent again.
    static func touch(_ entry: ServiceEntry) { entry.needsSync = true }
    static func touch(_ entry: FuelEntry) { entry.needsSync = true }

    /// Remember to delete a sent record on the server too.
    static func forget(_ entry: ServiceEntry) {
        guard let id = entry.serverID, let vin = entry.car?.serverVIN else { return }
        queueDelete("/api/vehicles/\(vin)/service-visits/\(id)")
    }

    static func forget(_ entry: FuelEntry) {
        guard let id = entry.serverID, let vin = entry.car?.serverVIN else { return }
        queueDelete("/api/vehicles/\(vin)/fuel/\(id)")
    }

    private static func queueDelete(_ path: String) {
        var list = UserDefaults.standard.stringArray(forKey: deletesKey) ?? []
        list.append(path)
        UserDefaults.standard.set(list, forKey: deletesKey)
    }

    /// Send what's changed. Cheap when nothing has (it only sends what's new),
    /// so it runs with every refresh while the app is open.
    static func run(client: APIClient, context: ModelContext, force: Bool = false) async {
        guard !running, force || Date().timeIntervalSince(lastRun) > 10 else { return }
        running = true
        defer { running = false; lastRun = Date() }

        // Deletes first.
        var left: [String] = []
        for path in UserDefaults.standard.stringArray(forKey: deletesKey) ?? [] {
            do { try await client.sendNoContent("DELETE", path) } catch let error as APIError where error.status == 404 {
                // Already gone.
            } catch { left.append(path) }
        }
        UserDefaults.standard.set(left, forKey: deletesKey)

        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        // Every vehicle of yours goes onto the server, so the website shows the
        // same garage as the app (VIN or not).
        for car in cars where car.serverVIN == nil && !car.isSharedWithMe && !car.vin.hasPrefix("DEMO") {
            await sendNew(car, client: client)
        }
        for car in cars {
            guard let vin = car.serverVIN, vin.count == 17, !car.sharedReadOnly else { continue }
            if !car.personSynced {
                struct Out: Decodable {}
                let body: [String: Any?] = ["user_id": car.personUserId]
                if (try? await client.send("PUT", "/api/vehicles/\(vin)/person", body: body) as Out) != nil {
                    car.personSynced = true
                }
            }
            for entry in car.services ?? [] where entry.needsSync {
                await send(entry, vin: vin, client: client)
            }
            // The server only knows fill-ups; charges and mileage-only entries stay here.
            for entry in car.fuelings ?? [] where entry.needsSync && entry.isFuel {
                await send(entry, vin: vin, client: client)
            }
        }
        try? context.save()
    }

    /// Add one of the phone's vehicles to the server, with its picture.
    static func sendNew(_ car: Car, client: APIClient) async {
        let known = ["Car", "Truck", "SUV", "Motorcycle", "ATV", "RV"]
        struct Made: Decodable { let vin: String }
        let vin = car.vin.uppercased()
        var body: [String: Any?] = [
            "nickname": car.title.isEmpty ? "My vehicle" : String(car.title.prefix(100)),
            "year": car.year, "make": car.make.isEmpty ? nil : car.make, "model": car.model.isEmpty ? nil : car.model,
            "vehicle_type": known.contains(car.vehicleType) ? car.vehicleType : "Car",
            "license_plate": car.plate.isEmpty ? nil : car.plate,
        ]
        if vin.count == 17 { body["vin"] = vin } else { body["identifier_type"] = "none" }
        var made: Made?
        do {
            made = try await client.send("POST", "/api/vehicles", body: body)
        } catch let error as APIError where vin.count == 17 && error.status == 409 {
            // Already on the server (an earlier try got through): use that one.
            made = Made(vin: vin)
        } catch let error as APIError where vin.count == 17 && (error.status == 400 || error.status == 422) {
            // A VIN the server won't take: add it without one.
            body["vin"] = nil
            body["identifier_type"] = "none"
            made = try? await client.send("POST", "/api/vehicles", body: body)
        } catch {}
        guard let made else { return }
        car.serverVIN = made.vin
        car.personSynced = car.personUserId == nil
        for entry in car.services ?? [] { entry.serverID = nil; entry.needsSync = true }
        for entry in car.fuelings ?? [] where entry.isFuel { entry.serverID = nil; entry.needsSync = true }
        if let photo = car.photo, let jpeg = smallJPEG(photo) {
            struct Photo: Decodable {}
            _ = try? await client.upload("/api/vehicles/\(made.vin)/photos", file: jpeg, filename: "vehicle.jpg",
                                         mime: "image/jpeg", fields: ["set_as_main": "true"]) as Photo
        }
    }

    private static func smallJPEG(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func send(_ entry: ServiceEntry, vin: String, client: APIClient) async {
        let kind = entry.catalog
        var items: [[String: Any]] = entry.lineItems.map { item in
            var line: [String: Any] = ["description": String(item.name.prefix(200)), "cost": round2(item.total)]
            if item.quantity != 1 { line["notes"] = "Qty \(Units.number(item.quantity, digits: 2)) × \(Units.money(item.unitPrice))" }
            return line
        }
        if items.isEmpty {
            var line: [String: Any] = ["description": String(entry.kind.prefix(200))]
            if let cost = entry.cost { line["cost"] = round2(cost) }
            items = [line]
        }
        // Tag the first line with the job type, so the server's reminders line up.
        if kind.code != "other_service", kind.code != "general_repair", kind.code != "modification", kind.code != "car_wash" {
            items[0]["maintenance_type"] = kind.code
        }
        let category = entry.category == "mod" ? "Upgrades" : kind.code == "state_inspection" ? "Inspection" : kind.code == "car_wash" ? "Detailing" : "Maintenance"
        for i in items.indices { items[i]["category"] = category }
        var notes = entry.notes
        if !entry.shop.isEmpty { notes = (notes.isEmpty ? "" : notes + "\n") + "Shop: \(entry.shop)" }
        let body: [String: Any?] = [
            "date": day.string(from: entry.date),
            "odometer_km": entry.odometerKm.map(round2),
            "notes": notes.isEmpty ? nil : notes,
            "service_category": category,
            "line_items": items,
        ]
        do {
            if let id = entry.serverID {
                var update = body.compactMapValues { $0 }.mapValues { Optional($0) }
                update.removeValue(forKey: "line_items")
                let _: Saved = try await client.send("PUT", "/api/vehicles/\(vin)/service-visits/\(id)", body: update)
            } else {
                let saved: Saved = try await client.send("POST", "/api/vehicles/\(vin)/service-visits", body: body)
                entry.serverID = saved.id
            }
            entry.needsSync = false
        } catch let error as APIError where error.status == 404 && entry.serverID != nil {
            entry.serverID = nil // Deleted on the website: send it fresh next time.
        } catch {}
    }

    private static func send(_ entry: FuelEntry, vin: String, client: APIClient) async {
        var body: [String: Any?] = [
            "vin": vin,
            "date": day.string(from: entry.date),
            "odometer_km": entry.odometerKm.map(round2),
            "liters": round3(entry.liters),
            "cost": entry.totalCost.map(round2),
            "is_full_tank": entry.fullTank,
            "notes": entry.notes.isEmpty ? nil : entry.notes,
        ]
        if !entry.station.isEmpty {
            body["station_name_freetext"] = String(entry.station.prefix(150))
            body["one_time_visit"] = true
        }
        do {
            if let id = entry.serverID {
                var update = body.compactMapValues { $0 }.mapValues { Optional($0) }
                update.removeValue(forKey: "vin")
                update.removeValue(forKey: "one_time_visit")
                let _: Saved = try await client.send("PUT", "/api/vehicles/\(vin)/fuel/\(id)", body: update)
            } else {
                let saved: Saved = try await client.send("POST", "/api/vehicles/\(vin)/fuel", body: body)
                entry.serverID = saved.id
            }
            entry.needsSync = false
        } catch let error as APIError where error.status == 404 && entry.serverID != nil {
            entry.serverID = nil
        } catch {}
    }

    private static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
    private static func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
}
