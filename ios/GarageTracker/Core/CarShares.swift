import CloudKit
import CryptoKit
import SwiftData
import UIKit

/// "Who can see this": one vehicle shared with the people its owner picks.
///
/// Each shared vehicle gets its own iCloud zone, owned by the owner and shared
/// only with the people they picked, not with the whole group. Everyone else's
/// phone never receives it at all. Inside, one record per thing, each an
/// encrypted copy (Apple can't read them):
///   • "car": its name, make, model, odometer and the rest, plus a small
///     picture. Only the owner writes this one.
///   • "service-…", "fuel-…", "reminder-…": anyone it's shared with can add,
///     change and delete these, so everyone keeps it maintained together.
/// Receipts, job photos, documents and drives stay on the phone that has them,
/// which keeps it tiny in iCloud.
///
/// Every phone keeps a full copy in its own garage and syncs the differences:
/// what changed in iCloud comes down, then what changed here goes up.
@MainActor
enum CarShares {
    static let zonePrefix = "car-"
    private static var lastRun = Date.distantPast
    private static var running = false

    // MARK: - Sharing

    /// Share a vehicle with exactly these people (iCloud names). Nobody left
    /// means it isn't shared any more, and its copies disappear from their phones.
    static func setPeople(_ car: Car, to people: [String], cloud: CloudFamily, context: ModelContext) async throws {
        guard cloud.available else { throw CloudError("Sign in to iCloud to share a vehicle.") }
        let before = Set(car.sharedWith)
        let after = Set(people)
        if after.isEmpty {
            try await unshare(car, cloud: cloud)
            await cloud.removeCarShare(car.id)
            car.sharedWith = []
            car.serverSharesSynced = false
            try? context.save()
            return
        }
        let zoneName = car.shareZone ?? zonePrefix + car.id.uuidString
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        var share: CKShare
        if car.shareZone == nil {
            _ = try await cloud.privateDB.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            share = CKShare(recordZoneID: zoneID)
            // Only the people added below, never "anyone with the link".
            share.publicPermission = .none
            forget(key(zoneID))
        } else if let existing = try? await cloud.privateDB.record(for: shareID) as? CKShare {
            share = existing
        } else {
            share = CKShare(recordZoneID: zoneID)
            share.publicPermission = .none
        }
        share[CKShare.SystemFieldKey.title] = car.title

        // Add the new people and take out the ones turned off.
        let adding = after.subtracting(share.participants.compactMap { $0.userIdentity.userRecordID?.recordName })
        if !adding.isEmpty {
            let ids = adding.map { CKRecord.ID(recordName: $0) }
            let found = try await cloud.container.shareParticipants(forUserRecordIDs: ids)
            var added = 0
            for (_, result) in found {
                if case .success(let participant) = result {
                    participant.permission = .readWrite
                    participant.role = .privateUser
                    share.addParticipant(participant)
                    added += 1
                }
            }
            if added < adding.count {
                if car.shareZone == nil {
                    _ = try? await cloud.privateDB.modifyRecordZones(saving: [], deleting: [zoneID])
                }
                throw CloudError("Couldn't find their iCloud account. Make sure they've opened GarageTracker since joining your group, then try again.")
            }
        }
        for participant in share.participants where participant.role != .owner {
            if let name = participant.userIdentity.userRecordID?.recordName, !after.contains(name) {
                share.removeParticipant(participant)
            }
        }
        let result = try await cloud.privateDB.modifyRecords(saving: [share], deleting: [], savePolicy: .changedKeys)
        if case .failure(let error)? = result.saveResults[shareID] { throw error }
        guard case .success(let saved)? = result.saveResults[shareID], let url = (saved as? CKShare)?.url else {
            throw CloudError("Couldn't share it right now. Try again in a moment.")
        }
        car.shareZone = zoneName
        car.sharedWith = Array(after).sorted()
        car.serverSharesSynced = false
        try? context.save()

        // Tell the new people, take the note back from the ones turned off.
        for user in after.subtracting(before) {
            await cloud.postCarShare(car.id, carName: car.title, url: url, for: user)
        }
        let removed = Array(before.subtracting(after))
        if !removed.isEmpty { await cloud.removeCarShare(car.id, for: removed) }
        await sync(cloud: cloud, context: context, force: true)
    }

    /// Stop sharing (also when the vehicle is deleted): its zone goes, and with
    /// it everyone else's copy.
    static func unshare(_ car: Car, cloud: CloudFamily) async throws {
        guard let zone = car.shareZone, car.shareOwner == nil else { return }
        let zoneID = CKRecordZone.ID(zoneName: zone, ownerName: CKCurrentUserDefaultName)
        do {
            _ = try await cloud.privateDB.modifyRecordZones(saving: [], deleting: [zoneID])
        } catch let error as CKError where error.code == .zoneNotFound {
            // Already gone.
        }
        forget(key(zoneID))
        car.shareZone = nil
    }

    /// The vehicle was deleted on this phone.
    static func deleted(_ id: UUID, zone: String, cloud: CloudFamily) async {
        let zoneID = CKRecordZone.ID(zoneName: zone, ownerName: CKCurrentUserDefaultName)
        _ = try? await cloud.privateDB.modifyRecordZones(saving: [], deleting: [zoneID])
        forget(key(zoneID))
        await cloud.removeCarShare(id)
    }

    // MARK: - Syncing

    /// Bring every shared vehicle up to date both ways. Cheap when nothing
    /// changed: iCloud only sends what's new since last time.
    static func sync(cloud: CloudFamily, context: ModelContext, force: Bool = false) async {
        guard cloud.available, !running, force || Date().timeIntervalSince(lastRun) > 90 else { return }
        running = true
        defer { running = false; lastRun = Date() }

        await openNewShares(cloud)
        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []

        // Yours.
        for car in cars where car.shareOwner == nil {
            guard let zone = car.shareZone else { continue }
            let zoneID = CKRecordZone.ID(zoneName: zone, ownerName: CKCurrentUserDefaultName)
            await syncZone(zoneID, db: cloud.privateDB, car: car, owner: true, context: context)
        }

        // Shared with you.
        guard let zones = try? await cloud.sharedDB.allRecordZones() else {
            try? context.save()
            return
        }
        var kept = Set<UUID>()
        for zone in zones where zone.zoneID.zoneName.hasPrefix(zonePrefix) {
            let zoneID = zone.zoneID
            let car: Car
            if let found = cars.first(where: { $0.shareZone == zoneID.zoneName && $0.shareOwner == zoneID.ownerName }) {
                car = found
            } else {
                car = Car()
                car.shareZone = zoneID.zoneName
                car.shareOwner = zoneID.ownerName
                context.insert(car)
                forget(key(zoneID))
            }
            kept.insert(car.id)
            await syncZone(zoneID, db: cloud.sharedDB, car: car, owner: false, context: context)
        }
        // No longer shared with you: their vehicle leaves your garage.
        for car in cars where car.shareOwner != nil && !kept.contains(car.id) {
            remove(car, context: context)
        }
        try? context.save()
    }

    /// Open the vehicles someone just shared with you.
    private static func openNewShares(_ cloud: CloudFamily) async {
        let doneKey = "carshare.opened"
        var opened = Set(UserDefaults.standard.stringArray(forKey: doneKey) ?? [])
        for note in cloud.carShareNotes() where !opened.contains(note.stamp) {
            do {
                let metadata = try await cloud.container.shareMetadata(for: note.url)
                if metadata.participantStatus != .accepted {
                    _ = try await cloud.container.accept(metadata)
                }
                opened.insert(note.stamp)
            } catch let error as CKError where [.unknownItem, .participantMayNeedVerification, .permissionFailure].contains(error.code) {
                // Taken back, or not for this account: don't keep trying.
                opened.insert(note.stamp)
            } catch {}
        }
        UserDefaults.standard.set(Array(opened.suffix(200)), forKey: doneKey)
    }

    private static func syncZone(_ zoneID: CKRecordZone.ID, db: CKDatabase, car: Car, owner: Bool, context: ModelContext) async {
        let key = key(zoneID)
        var synced = fingerprints(key)
        var token = loadToken(key)

        // 1. What changed in iCloud comes down.
        do {
            var more = true
            while more {
                let changes = try await db.recordZoneChanges(inZoneWith: zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard case .success(let mod) = result, !(mod.record is CKShare) else { continue }
                    let name = mod.record.recordID.recordName
                    if let fp = mod.record["fp"] as? String, synced[name] == fp { continue }
                    if let applied = apply(mod.record, to: car, owner: owner, context: context) {
                        synced[name] = applied
                    }
                }
                for deletion in changes.deletions {
                    let name = deletion.recordID.recordName
                    delete(name, from: car, owner: owner, context: context)
                    synced.removeValue(forKey: name)
                }
                token = changes.changeToken
                more = changes.moreComing
            }
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone].contains(error.code) {
            if owner {
                // Unshared from another of your phones.
                forget(key)
                car.shareZone = nil
                car.sharedWith = []
                car.serverSharesSynced = false
            } else {
                remove(car, context: context)
            }
            return
        } catch {
            return // Try again next time.
        }
        saveToken(token, key)
        saveFingerprints(synced, key)

        // 2. What changed on this phone goes up.
        var saving: [CKRecord] = []
        var pending: [String: String] = [:]
        var names = Set<String>()
        func add(_ name: String, kind: String, data: Data?, thumb: Data? = nil) {
            guard let data else { return }
            names.insert(name)
            let fp = fingerprint(data, extra: thumb?.count)
            guard synced[name] != fp else { return }
            let record = CKRecord(recordType: "CarItem", recordID: .init(recordName: name, zoneID: zoneID))
            record["kind"] = kind
            record["fp"] = fp
            record.encryptedValues["data"] = data
            if let thumb { record.encryptedValues["thumb"] = thumb }
            saving.append(record)
            pending[name] = fp
        }
        if owner {
            let ownerName = UserDefaults.standard.string(forKey: CloudFamily.nameKey) ?? ""
            add("car", kind: "car", data: encode(CarSnap(car, ownerName: ownerName)), thumb: thumbnail(car.photo))
        }
        if !car.sharedReadOnly {
            for entry in car.services ?? [] { add("service-\(entry.id.uuidString)", kind: "service", data: encode(ServiceSnap(entry))) }
            for entry in car.fuelings ?? [] { add("fuel-\(entry.id.uuidString)", kind: "fuel", data: encode(FuelSnap(entry))) }
            for item in car.reminders ?? [] { add("reminder-\(item.id.uuidString)", kind: "reminder", data: encode(ReminderSnap(item))) }
        }
        // Deleted here: delete there too (never the owner's "car").
        let deleting = synced.keys.filter { !names.contains($0) && $0 != "car" }
            .map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        guard !saving.isEmpty || !deleting.isEmpty else { return }

        var start = 0
        let all: [(CKRecord?, CKRecord.ID?)] = saving.map { ($0, nil) } + deleting.map { (nil, $0) }
        while start < all.count {
            let chunk = all[start..<min(start + 200, all.count)]
            start += 200
            let save = chunk.compactMap { $0.0 }
            let drop = chunk.compactMap { $0.1 }
            guard let result = try? await db.modifyRecords(saving: save, deleting: drop, savePolicy: .allKeys, atomically: false) else { continue }
            for (id, outcome) in result.saveResults {
                if case .success = outcome, let fp = pending[id.recordName] { synced[id.recordName] = fp }
            }
            for (id, outcome) in result.deleteResults {
                switch outcome {
                case .success: synced.removeValue(forKey: id.recordName)
                case .failure(let error as CKError) where error.code == .unknownItem: synced.removeValue(forKey: id.recordName)
                default: break
                }
            }
        }
        saveFingerprints(synced, key)
    }

    // MARK: - Coming down

    /// Put one record from iCloud into this phone's garage. Returns the
    /// fingerprint of what's here now, so it isn't sent straight back.
    private static func apply(_ record: CKRecord, to car: Car, owner: Bool, context: ModelContext) -> String? {
        let name = record.recordID.recordName
        guard let data = record.encryptedValues["data"] as? Data else { return nil }
        if name == "car" {
            // Only the owner changes the vehicle itself.
            guard !owner, let snap = try? decoder.decode(CarSnap.self, from: data) else { return nil }
            snap.apply(to: car)
            if let thumb = record.encryptedValues["thumb"] as? Data { car.photo = thumb } else if snap.photoSize == 0 { car.photo = nil }
            return record["fp"] as? String
        }
        let parts = name.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "service":
            guard let snap = try? decoder.decode(ServiceSnap.self, from: data) else { return nil }
            let entry: ServiceEntry
            if let found = car.services?.first(where: { $0.id == id }) {
                entry = found
            } else {
                entry = ServiceEntry(kind: snap.kind)
                entry.id = id
                context.insert(entry)
                entry.car = car
            }
            snap.apply(to: entry)
            entry.needsSync = true
            car.noteOdometer(entry.odometerKm)
            return fingerprint(encode(ServiceSnap(entry)))
        case "fuel":
            guard let snap = try? decoder.decode(FuelSnap.self, from: data) else { return nil }
            let entry: FuelEntry
            if let found = car.fuelings?.first(where: { $0.id == id }) {
                entry = found
            } else {
                entry = FuelEntry(liters: snap.liters)
                entry.id = id
                context.insert(entry)
                entry.car = car
            }
            snap.apply(to: entry)
            entry.needsSync = true
            car.noteOdometer(entry.odometerKm)
            return fingerprint(encode(FuelSnap(entry)))
        case "reminder":
            guard let snap = try? decoder.decode(ReminderSnap.self, from: data) else { return nil }
            let item: ReminderItem
            if let found = car.reminders?.first(where: { $0.id == id }) {
                item = found
            } else {
                item = ReminderItem(title: snap.title)
                item.id = id
                context.insert(item)
                item.car = car
            }
            snap.apply(to: item)
            Notifier.schedule(item)
            return fingerprint(encode(ReminderSnap(item)))
        default:
            return nil
        }
    }

    /// Someone deleted a record: delete it here too.
    private static func delete(_ name: String, from car: Car, owner: Bool, context: ModelContext) {
        let parts = name.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return }
        switch parts[0] {
        case "service":
            if let entry = car.services?.first(where: { $0.id == id }) {
                if owner { GarageSync.forget(entry) }
                context.delete(entry)
            }
        case "fuel":
            if let entry = car.fuelings?.first(where: { $0.id == id }) {
                if owner { GarageSync.forget(entry) }
                context.delete(entry)
            }
        case "reminder":
            if let item = car.reminders?.first(where: { $0.id == id }) {
                Notifier.cancel(item)
                context.delete(item)
            }
        default:
            break
        }
    }

    /// Someone else's vehicle that isn't shared with you any more.
    private static func remove(_ car: Car, context: ModelContext) {
        if let zone = car.shareZone, let owner = car.shareOwner {
            forget(key(CKRecordZone.ID(zoneName: zone, ownerName: owner)))
        }
        for item in car.reminders ?? [] { Notifier.cancel(item) }
        context.delete(car)
    }

    // MARK: - Copies

    struct CarSnap: Codable {
        var name = "", make = "", model = "", trim = "", vin = "", plate = ""
        var year: Int?
        var vehicleType = "Car", fuelType = "", engine = "", powertrain = ""
        var exteriorColor = "", interiorColor = "", tireSize = "", tirePressure = ""
        var oilType = "", oilCapacity = "", oilFilter = "", airFilter = "", cabinFilter = ""
        var cardColor = ""
        var odometerKm: Double = 0
        var odometerUpdated: Date?
        var tankLiters: Double?
        var batteryKWh: Double?
        var oilIntervalKm: Double = 8046.72
        var ownerName = ""
        var photoSize = 0

        init(_ c: Car, ownerName: String) {
            name = c.name; make = c.make; model = c.model; trim = c.trim; vin = c.vin; plate = c.plate
            year = c.year
            vehicleType = c.vehicleType; fuelType = c.fuelType; engine = c.engine; powertrain = c.powertrain
            exteriorColor = c.exteriorColor; interiorColor = c.interiorColor; tireSize = c.tireSize; tirePressure = c.tirePressure
            oilType = c.oilType; oilCapacity = c.oilCapacity; oilFilter = c.oilFilter; airFilter = c.airFilter; cabinFilter = c.cabinFilter
            cardColor = c.cardColor
            odometerKm = c.odometerKm; odometerUpdated = c.odometerUpdated
            tankLiters = c.tankLiters; batteryKWh = c.batteryKWh; oilIntervalKm = c.oilIntervalKm
            self.ownerName = ownerName
            photoSize = c.photo?.count ?? 0
        }

        func apply(to c: Car) {
            c.name = name; c.make = make; c.model = model; c.trim = trim; c.vin = vin; c.plate = plate
            c.year = year
            c.vehicleType = vehicleType; c.fuelType = fuelType; c.engine = engine; c.powertrain = powertrain
            c.exteriorColor = exteriorColor; c.interiorColor = interiorColor; c.tireSize = tireSize; c.tirePressure = tirePressure
            c.oilType = oilType; c.oilCapacity = oilCapacity; c.oilFilter = oilFilter; c.airFilter = airFilter; c.cabinFilter = cabinFilter
            c.cardColor = cardColor
            if odometerKm > c.odometerKm {
                c.odometerKm = odometerKm
                c.odometerUpdated = odometerUpdated
            }
            c.tankLiters = tankLiters; c.batteryKWh = batteryKWh; c.oilIntervalKm = oilIntervalKm
            c.sharedByName = ownerName
        }
    }

    struct ServiceSnap: Codable {
        var date: Date
        var kind: String
        var odometerKm: Double?
        var cost: Double?
        var shop: String
        var notes: String
        var category: String
        var code: String
        var lineItemsData: Data?
        var diy: Bool
        var address: String
        var latitude: Double?
        var longitude: Double?

        init(_ e: ServiceEntry) {
            date = e.date; kind = e.kind; odometerKm = e.odometerKm; cost = e.cost; shop = e.shop; notes = e.notes
            category = e.category; code = e.code; lineItemsData = e.lineItemsData; diy = e.diy
            address = e.address; latitude = e.latitude; longitude = e.longitude
        }

        func apply(to e: ServiceEntry) {
            e.date = date; e.kind = kind; e.odometerKm = odometerKm; e.cost = cost; e.shop = shop; e.notes = notes
            e.category = category; e.code = code; e.lineItemsData = lineItemsData; e.diy = diy
            e.address = address; e.latitude = latitude; e.longitude = longitude
        }
    }

    struct FuelSnap: Codable {
        var date: Date
        var liters: Double
        var totalCost: Double?
        var odometerKm: Double?
        var fullTank: Bool
        var station: String
        var grade: String
        var notes: String
        var address: String
        var latitude: Double?
        var longitude: Double?
        var kind: String
        var kWh: Double
        var chargeSpot: String
        var batteryFrom: Int?
        var batteryTo: Int?
        var chargeMinutes: Int?

        init(_ e: FuelEntry) {
            date = e.date; liters = e.liters; totalCost = e.totalCost; odometerKm = e.odometerKm; fullTank = e.fullTank
            station = e.station; grade = e.grade; notes = e.notes; address = e.address
            latitude = e.latitude; longitude = e.longitude
            kind = e.kind; kWh = e.kWh; chargeSpot = e.chargeSpot
            batteryFrom = e.batteryFrom; batteryTo = e.batteryTo; chargeMinutes = e.chargeMinutes
        }

        func apply(to e: FuelEntry) {
            e.date = date; e.liters = liters; e.totalCost = totalCost; e.odometerKm = odometerKm; e.fullTank = fullTank
            e.station = station; e.grade = grade; e.notes = notes; e.address = address
            e.latitude = latitude; e.longitude = longitude
            e.kind = kind; e.kWh = kWh; e.chargeSpot = chargeSpot
            e.batteryFrom = batteryFrom; e.batteryTo = batteryTo; e.chargeMinutes = chargeMinutes
        }
    }

    struct ReminderSnap: Codable {
        var title: String
        var dueDate: Date?
        var dueOdometerKm: Double?
        var repeatMonths: Int?
        var repeatKm: Double?
        var done: Bool
        var notes: String
        var starred: Bool
        var enabled: Bool
        var code: String

        init(_ r: ReminderItem) {
            title = r.title; dueDate = r.dueDate; dueOdometerKm = r.dueOdometerKm; repeatMonths = r.repeatMonths
            repeatKm = r.repeatKm; done = r.done; notes = r.notes; starred = r.starred; enabled = r.enabled; code = r.code
        }

        func apply(to r: ReminderItem) {
            r.title = title; r.dueDate = dueDate; r.dueOdometerKm = dueOdometerKm; r.repeatMonths = repeatMonths
            r.repeatKm = repeatKm; r.done = done; r.notes = notes; r.starred = starred; r.enabled = enabled; r.code = code
        }
    }

    // MARK: - Helpers

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return e
    }()
    private static let decoder = JSONDecoder()

    private static func encode<T: Encodable>(_ value: T) -> Data? { try? encoder.encode(value) }

    private static func fingerprint(_ data: Data?, extra: Int? = nil) -> String {
        var hasher = SHA256()
        if let data { hasher.update(data: data) }
        if let extra { hasher.update(data: Data(String(extra).utf8)) }
        return hasher.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// A small copy of the vehicle's picture for the people it's shared with.
    private static var thumbs: [Int: Data] = [:]
    private static func thumbnail(_ photo: Data?) -> Data? {
        guard let photo else { return nil }
        if let done = thumbs[photo.count] { return done }
        guard let image = UIImage(data: photo) else { return nil }
        let side: CGFloat = 480
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.7) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        thumbs = [photo.count: small]
        return small
    }

    private static func key(_ zoneID: CKRecordZone.ID) -> String { "\(zoneID.ownerName)|\(zoneID.zoneName)" }

    private static func fingerprints(_ key: String) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: "carshare.fp.\(key)") as? [String: String] ?? [:]
    }

    private static func saveFingerprints(_ list: [String: String], _ key: String) {
        UserDefaults.standard.set(list, forKey: "carshare.fp.\(key)")
    }

    private static func loadToken(_ key: String) -> CKServerChangeToken? {
        guard let data = UserDefaults.standard.data(forKey: "carshare.token.\(key)") else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }

    private static func saveToken(_ token: CKServerChangeToken?, _ key: String) {
        guard let token, let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(data, forKey: "carshare.token.\(key)")
    }

    private static func forget(_ key: String) {
        UserDefaults.standard.removeObject(forKey: "carshare.fp.\(key)")
        UserDefaults.standard.removeObject(forKey: "carshare.token.\(key)")
    }

    // MARK: - The server copy

    /// With a server keeping a copy: make its "who can see this" match the
    /// app's, so the website shows the same thing.
    static func mirrorToServer(app: AppModel, client: APIClient, context: ModelContext) async {
        let cars = ((try? context.fetch(FetchDescriptor<Car>())) ?? [])
            .filter { !$0.serverSharesSynced && !$0.isSharedWithMe && $0.serverVIN != nil }
        guard !cars.isEmpty else { return }
        struct Users: Decodable { let users: [ServerPerson] }
        guard let people = (try? await client.get("/api/auth/users/shareable") as Users)?.users else { return }
        let names = Dictionary(app.cloud.otherMembers().map { ($0.user, $0.name) }, uniquingKeysWith: { a, _ in a })
        for car in cars {
            guard let vin = car.serverVIN else { continue }
            var want = Set<Int>()
            var allFound = true
            for user in car.sharedWith {
                if let id = app.cloud.serverInviteState(for: user)?.serverUserId ?? ServerPerson.match(names[user], in: people)?.id {
                    want.insert(id)
                } else {
                    allFound = false // Not on the server yet; try again later.
                }
            }
            guard let shares = (try? await client.get("/api/family/vehicles/\(vin)/shares") as ServerShares)?.shares else { continue }
            var ok = true
            for share in shares where !want.contains(share.user.id) {
                do { try await client.sendNoContent("DELETE", "/api/family/shares/\(share.id)") } catch { ok = false }
            }
            let have = Set(shares.map(\.user.id))
            for id in want.subtracting(have) {
                let body: [String: Any?] = ["user_id": id, "permission": "write"]
                do { let _: ServerShare = try await client.send("POST", "/api/family/vehicles/\(vin)/shares", body: body) } catch { ok = false }
            }
            if ok && allFound { car.serverSharesSynced = true }
        }
        try? context.save()
    }
}

/// Someone on the family server you can share a vehicle with.
struct ServerPerson: Decodable, Hashable {
    let id: Int
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }

    /// The server account for someone in your iCloud group, by name.
    static func match(_ name: String?, in people: [ServerPerson]) -> ServerPerson? {
        guard let name = name?.trimmingCharacters(in: .whitespaces).lowercased(), !name.isEmpty else { return nil }
        if let same = people.first(where: { $0.displayName.lowercased() == name }) { return same }
        let first = name.split(separator: " ").first.map(String.init) ?? name
        let matches = people.filter { ($0.displayName.lowercased().split(separator: " ").first.map(String.init) ?? "") == first }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// A vehicle's shares on the family server.
struct ServerShare: Decodable {
    struct Person: Decodable { let id: Int }
    let id: Int
    let user: Person
    let permission: String
}

struct ServerShares: Decodable {
    let shares: [ServerShare]
}

/// With the family on a server (no iCloud): vehicles someone shared with you
/// there join your garage, and leave it when they're unshared.
@MainActor
enum ServerShared {
    static func update(_ vehicles: [GarageVehicle], client: APIClient, context: ModelContext) async {
        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        let shared = vehicles.filter(\.sharedWithMe)
        var imported = Set(UserDefaults.standard.stringArray(forKey: "garage.imported") ?? [])
        for vehicle in shared {
            let car: Car
            if let found = cars.first(where: { $0.serverVIN == vehicle.vin }) {
                car = found
            } else {
                car = Car(name: vehicle.nickname ?? "", year: vehicle.year, make: vehicle.make ?? "", model: vehicle.model ?? "",
                          vin: vehicle.vin, vehicleType: vehicle.vehicleType ?? "Car")
                car.serverVIN = vehicle.vin
                if let km = vehicle.latestOdometerKm?.value, km > 0 { car.noteOdometer(km) }
                if let path = vehicle.mainPhotoUrl { car.photo = try? await client.data(path) }
                context.insert(car)
                imported.insert(vehicle.vin)
            }
            car.serverShared = true
            car.sharedByName = vehicle.sharedByName ?? vehicle.sharedByUsername ?? ""
            car.sharedReadOnly = vehicle.sharePermission == "read"
        }
        // Unshared: it leaves your garage (it's still theirs).
        let still = Set(shared.map(\.vin))
        for car in cars where car.serverShared && !still.contains(car.serverVIN ?? "") {
            for item in car.reminders ?? [] { Notifier.cancel(item) }
            if let vin = car.serverVIN { imported.remove(vin) }
            context.delete(car)
        }
        UserDefaults.standard.set(Array(imported), forKey: "garage.imported")
        try? context.save()
    }
}
