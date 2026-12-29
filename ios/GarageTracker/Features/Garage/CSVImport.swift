import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Bring fill-ups (or charges) in from a spreadsheet or another app's export
// (Fuelly, Drivvo, Excel...): pick the file, match its columns, check a
// preview, and the import skips anything that's already in the log.

struct CSVImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cars: [Car]

    enum Field: String, CaseIterable, Identifiable {
        case date, odometer, amount, kWh, total, unitPrice, full, partial, station, notes
        var id: String { rawValue }
        var title: String {
            switch self {
            case .date: return "Date"
            case .odometer: return "Odometer"
            case .amount: return "Gallons or liters"
            case .kWh: return "Energy (kWh)"
            case .total: return "Total paid"
            case .unitPrice: return "Price per unit"
            case .full: return "Full tank (yes/no)"
            case .partial: return "Partial (yes/no)"
            case .station: return "Station"
            case .notes: return "Notes"
            }
        }
        /// Header words that usually mean this column.
        var hints: [String] {
            switch self {
            case .date: return ["date", "time", "day"]
            case .odometer: return ["odometer", "odo", "mileage", "km stand", "kilometerstand"]
            case .amount: return ["gallon", "liter", "litre", "volume", "quantity", "fuel amount", "menge"]
            case .kWh: return ["kwh", "energy"]
            case .total: return ["total", "cost", "paid", "betrag", "kosten"]
            case .unitPrice: return ["price", "per gallon", "per liter", "unit", "preis"]
            case .full: return ["full", "filled", "voll"]
            case .partial: return ["partial", "missed", "teil"]
            case .station: return ["station", "location", "place", "brand", "tankstelle"]
            case .notes: return ["note", "comment", "tags", "memo"]
            }
        }
    }

    @State private var picking = false
    @State private var fileName = ""
    @State private var headers: [String] = []
    @State private var rows: [[String]] = []
    @State private var mapping: [Field: Int] = [:]
    @State private var carID: UUID?
    @State private var asCharges = false
    @State private var useMiles = Units.miles
    @State private var useGallons = Units.gallons
    @State private var problem: String?
    @State private var done: String?

    private var car: Car? { cars.first { $0.id == carID } ?? cars.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let done {
                        result(done)
                    } else if headers.isEmpty {
                        start
                    } else {
                        setup
                        columns
                        preview
                    }
                }
                .padding(16)
            }
            .background(Color.hubBackground)
            .navigationTitle("Import from CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(done == nil ? "Cancel" : "Done") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if done == nil && !headers.isEmpty {
                    let plan = self.plan
                    Button { importRows(plan) } label: {
                        Text(plan.new.isEmpty ? "Nothing new to import" : "Import \(plan.new.count) \(asCharges ? "charges" : "fill-ups")")
                            .font(.rounded(16, .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(plan.new.isEmpty ? Color.gray : Color.brand, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(plan.new.isEmpty)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .background(Color.hubBackground)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
                if case let .success(url) = result { load(url) }
            }
            .onAppear { carID = cars.first?.id }
        }
    }

    // MARK: Steps

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "tablecells.badge.ellipsis").font(.system(size: 40, design: .rounded)).foregroundStyle(Color.brand)
            Text("Bring in your history").font(.rounded(22, .bold))
            Text("Export a CSV file from your spreadsheet or another app, like Fuelly or Drivvo, then pick it here. You'll match the columns and see a preview before anything is added.")
                .font(.rounded(14)).foregroundStyle(.secondary)
            Text("Rows already in your log are skipped, so it's safe to import the same file twice.")
                .font(.rounded(13)).foregroundStyle(.secondary)
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.rounded(13, .semibold)).foregroundStyle(Color.important) }
            Button { picking = true } label: {
                Label("Choose a CSV file", systemImage: "doc.badge.plus")
                    .font(.rounded(16, .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color.brand, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .card(padding: 18, radius: 22)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(fileName, systemImage: "doc.text").font(.rounded(14, .semibold)).lineLimit(1)
                Spacer()
                Button("Change") { picking = true }.font(.rounded(13, .semibold))
            }
            Text("\(rows.count) rows").font(.rounded(12)).foregroundStyle(.secondary)
            if cars.count > 1 {
                Picker("Vehicle", selection: $carID) {
                    ForEach(cars) { Text($0.title).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu)
            }
            if car?.canCharge == true {
                Picker("These are", selection: $asCharges) {
                    Text("Fill-ups").tag(false)
                    Text("Charges").tag(true)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                Picker("Distance", selection: $useMiles) {
                    Text("Miles").tag(true)
                    Text("Kilometers").tag(false)
                }
                .pickerStyle(.segmented)
                if !asCharges {
                    Picker("Volume", selection: $useGallons) {
                        Text("Gallons").tag(true)
                        Text("Liters").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .card(padding: 14, radius: 20)
    }

    private var columns: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Match the columns").font(.rounded(16, .bold))
            Text("We guessed from the headings. Change any that are wrong.").font(.rounded(12)).foregroundStyle(.secondary)
            ForEach(fields) { field in
                HStack {
                    Text(field.title).font(.rounded(14))
                    Spacer()
                    Picker(field.title, selection: Binding(get: { mapping[field] ?? -1 }, set: { mapping[field] = $0 < 0 ? nil : $0 })) {
                        Text("Not in this file").tag(-1)
                        ForEach(headers.indices, id: \.self) { i in Text(headers[i].isEmpty ? "Column \(i + 1)" : headers[i]).tag(i) }
                    }
                    .pickerStyle(.menu)
                }
                Divider()
            }
        }
        .card(padding: 14, radius: 20)
    }

    private var fields: [Field] {
        asCharges ? [.date, .odometer, .kWh, .total, .unitPrice, .station, .notes]
                  : [.date, .odometer, .amount, .total, .unitPrice, .full, .partial, .station, .notes]
    }

    private var preview: some View {
        let plan = self.plan
        return VStack(alignment: .leading, spacing: 8) {
            Text("Preview").font(.rounded(16, .bold))
            HStack(spacing: 8) {
                InfoChip(text: "\(plan.new.count) new", symbol: "plus.circle.fill")
                if plan.duplicates > 0 { InfoChip(text: "\(plan.duplicates) already in your log", symbol: "equal.circle") }
                if plan.unreadable > 0 { InfoChip(text: "\(plan.unreadable) can't be read", symbol: "exclamationmark.circle") }
            }
            ForEach(Array(plan.new.prefix(6).enumerated()), id: \.offset) { _, row in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.date.formatted(date: .abbreviated, time: .omitted)).font(.rounded(13, .semibold))
                        Text(row.odometerKm.map { Format.distance(km: $0) } ?? "No mileage").font(.rounded(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(row.total.map(Units.money) ?? "-").font(.rounded(13, .semibold))
                        Text(asCharges ? "\(Units.number(row.amount, digits: 1)) kWh"
                                       : "\(Units.number(Units.displayVolume(liters: row.amount), digits: 2)) \(Units.volumeUnit)")
                            .font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if mapping[.date] == nil {
                Text("Pick the Date column to import.").font(.rounded(12, .semibold)).foregroundStyle(Color.important)
            }
        }
        .card(padding: 14, radius: 20)
    }

    private func result(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 46, design: .rounded)).foregroundStyle(Color.brand)
            Text("Imported").font(.rounded(22, .bold))
            Text(text).font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 24, radius: 22)
    }

    // MARK: Reading the file

    private func load(_ url: URL) {
        problem = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            problem = "Couldn't open that file."
            return
        }
        let table = CSV.parse(text)
        guard let first = table.first, table.count > 1 else {
            problem = "That file doesn't have any rows."
            return
        }
        fileName = url.lastPathComponent
        headers = first.map { $0.trimmingCharacters(in: .whitespaces) }
        rows = Array(table.dropFirst()).filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guess()
    }

    /// Match columns by their headings.
    private func guess() {
        var taken = Set<Int>()
        var found: [Field: Int] = [:]
        // The specific ones first, so "Price" doesn't grab "Total price".
        for field in [Field.kWh, .odometer, .partial, .full, .total, .amount, .unitPrice, .date, .station, .notes] {
            let match = headers.indices.first { i in
                !taken.contains(i) && field.hints.contains { headers[i].lowercased().contains($0) }
            }
            if let match { found[field] = match; taken.insert(match) }
        }
        mapping = found
        asCharges = found[.kWh] != nil && found[.amount] == nil
        let lower = headers.joined(separator: " ").lowercased()
        if lower.contains("liter") || lower.contains("litre") { useGallons = false }
        if lower.contains("gallon") { useGallons = true }
        if lower.contains("km") { useMiles = false }
    }

    // MARK: Planning the import

    struct Row {
        let date: Date
        let odometerKm: Double?
        /// Liters for fill-ups, kWh for charges.
        let amount: Double
        let total: Double?
        let full: Bool
        let station: String
        let notes: String
    }

    struct Plan {
        var new: [Row] = []
        var duplicates = 0
        var unreadable = 0
    }

    private var plan: Plan {
        var out = Plan()
        guard let car, let dateColumn = mapping[.date] else { return out }
        let existing = (car.fuelings ?? []).filter { asCharges ? $0.isCharge : $0.isFuel }
        for row in rows {
            func cell(_ field: Field) -> String? {
                guard let i = mapping[field], i < row.count else { return nil }
                let value = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
            guard dateColumn < row.count, let date = CSV.date(row[dateColumn]) else { out.unreadable += 1; continue }
            let odometer = cell(.odometer).flatMap(CSV.number).map { useMiles ? $0 * 1.609344 : $0 }
            let total = cell(.total).flatMap(CSV.number)
            let price = cell(.unitPrice).flatMap(CSV.number)
            var amount = (asCharges ? cell(.kWh) : cell(.amount)).flatMap(CSV.number)
            if amount == nil, let total, let price, price > 0 { amount = total / price }
            guard var amount, amount > 0 else { out.unreadable += 1; continue }
            if !asCharges && useGallons { amount *= Units.litersPerGallon }
            var full = true
            if let text = cell(.full) { full = CSV.yes(text) || text.lowercased() == "full" }
            if let text = cell(.partial) { full = !(CSV.yes(text) || text.lowercased() == "partial") }
            let cost = total ?? price.map { p in p * (asCharges ? amount : (useGallons ? amount / Units.litersPerGallon : amount)) }
            let candidate = Row(date: date, odometerKm: odometer, amount: amount, total: cost, full: full,
                                station: cell(.station) ?? "", notes: cell(.notes) ?? "")
            let duplicate = existing.contains { e in
                guard Calendar.current.isDate(e.date, inSameDayAs: date) else { return false }
                if let a = e.odometerKm, let b = odometer, abs(a - b) < 2 { return true }
                if let a = e.totalCost, let b = cost, abs(a - b) < 0.02 { return true }
                return abs((asCharges ? e.kWh : e.liters) - amount) < 0.05
            } || out.new.contains { Calendar.current.isDate($0.date, inSameDayAs: date) && $0.odometerKm == odometer && abs($0.amount - amount) < 0.05 }
            if duplicate { out.duplicates += 1 } else { out.new.append(candidate) }
        }
        out.new.sort { $0.date > $1.date }
        return out
    }

    private func importRows(_ plan: Plan) {
        guard let car else { return }
        for row in plan.new {
            let entry = FuelEntry(date: row.date, liters: asCharges ? 0 : row.amount, totalCost: row.total,
                                  odometerKm: row.odometerKm, fullTank: row.full, station: row.station)
            entry.notes = row.notes
            entry.kind = asCharges ? "charge" : "fuel"
            if asCharges { entry.kWh = row.amount; entry.needsSync = false }
            context.insert(entry)
            entry.car = car
            car.noteOdometer(row.odometerKm)
        }
        try? context.save()
        var parts = ["\(plan.new.count) \(asCharges ? "charges" : "fill-ups") added to \(car.title)."]
        if plan.duplicates > 0 { parts.append("\(plan.duplicates) were already there and skipped.") }
        if plan.unreadable > 0 { parts.append("\(plan.unreadable) rows couldn't be read.") }
        done = parts.joined(separator: " ")
    }
}

/// A small CSV reader: quotes, commas or semicolons or tabs, and the date
/// and number styles spreadsheets use.
enum CSV {
    static func parse(_ text: String) -> [[String]] {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let delimiter: Character = [",", ";", "\t"].max { a, b in
            firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count
        } ?? ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" {
                quoted = true
            } else if c == delimiter {
                row.append(field); field = ""
            } else if c == "\n" {
                row.append(field); rows.append(row); row = []; field = ""
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    static func number(_ text: String) -> Double? {
        var t = text.filter { "0123456789.,-".contains($0) }
        guard !t.isEmpty else { return nil }
        let hasDot = t.contains("."), hasComma = t.contains(",")
        if hasDot && hasComma {
            // Whichever comes last is the decimal point.
            if t.lastIndex(of: ",")! > t.lastIndex(of: ".")! {
                t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                t = t.replacingOccurrences(of: ",", with: "")
            }
        } else if hasComma {
            let after = t.split(separator: ",").last.map(\.count) ?? 0
            t = after == 3 && t.filter({ $0 == "," }).count >= 1 && !t.hasPrefix("0,")
                ? t.replacingOccurrences(of: ",", with: "")
                : t.replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }

    static func yes(_ text: String) -> Bool {
        ["1", "yes", "y", "true", "x", "ja"].contains(text.lowercased())
    }

    private static let formats = [
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd",
        "M/d/yyyy H:mm", "M/d/yyyy h:mm a", "M/d/yyyy", "M/d/yy",
        "dd.MM.yyyy HH:mm", "dd.MM.yyyy", "d MMM yyyy", "MMM d, yyyy", "yyyy/MM/dd",
    ]

    static func date(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let d = formatter.date(from: t) { return d }
        }
        return ISO8601DateFormatter().date(from: t)
    }
}
