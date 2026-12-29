import Charts
import PhotosUI
import SwiftData
import SwiftUI
import UserNotifications
import Vision

// Electric and plug-in hybrid vehicles: charging sessions, efficiency in
// mi/kWh and an "electric" look (glowing cyan on deep navy, lightning bolts)
// that sets them apart from gas. Also mileage-only entries and the
// "add the mileage later" reminder, shared with gas fill-ups.

// MARK: - What powers it

enum Powertrain: String, CaseIterable, Identifiable {
    case gas, hybrid, plugin, electric

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gas: return "Gas"
        case .hybrid: return "Hybrid"
        case .plugin: return "Plug-in hybrid"
        case .electric: return "Electric"
        }
    }

    var symbol: String {
        switch self {
        case .gas: return "fuelpump.fill"
        case .hybrid: return "leaf.fill"
        case .plugin: return "powerplug.fill"
        case .electric: return "bolt.fill"
        }
    }

    /// From the fuel type a VIN lookup gives ("Electric", "Gasoline"...).
    static func guess(fuelType: String) -> Powertrain {
        let type = fuelType.lowercased()
        if type.contains("plug") { return .plugin }
        if type.contains("electric") && !type.contains("gas") { return .electric }
        if type.contains("hybrid") { return .hybrid }
        return .gas
    }

    var detail: String {
        switch self {
        case .gas: return "Gas or diesel fill-ups"
        case .hybrid: return "Gas fill-ups; it charges itself"
        case .plugin: return "Gas fill-ups and charging"
        case .electric: return "Charging only"
        }
    }
}

extension Car {
    /// What powers it: picked by the owner, or worked out from the VIN lookup.
    var drive: Powertrain {
        Powertrain(rawValue: powertrain) ?? Powertrain.guess(fuelType: fuelType)
    }

    var canCharge: Bool { drive == .electric || drive == .plugin }
    var burnsFuel: Bool { drive != .electric }

    struct EfficiencyPoint: Hashable {
        let date: Date
        let kmPerKWh: Double
    }

    /// Distance per kWh for each charge: the miles since the charge before,
    /// over the energy this charge put back.
    var efficiencyPoints: [EfficiencyPoint] {
        let charges = sortedCharges.filter { $0.odometerKm != nil && $0.kWh > 0 }.reversed()
        var out: [EfficiencyPoint] = []
        var lastKm: Double?
        for charge in charges {
            guard let km = charge.odometerKm else { continue }
            if let start = lastKm, km > start {
                let value = (km - start) / charge.kWh
                // Skip readings that can't be right (a missed charge, a typo).
                if value > 0.5 && value < 15 { out.append(EfficiencyPoint(date: charge.date, kmPerKWh: value)) }
            }
            lastKm = km
        }
        return out
    }

    var averageKmPerKWh: Double? {
        let points = efficiencyPoints
        guard !points.isEmpty else { return nil }
        return points.map(\.kmPerKWh).reduce(0, +) / Double(points.count)
    }
}

/// The electric look, and mi/kWh in the phone's units.
enum Volt {
    static let cyan = Color(red: 0.25, green: 0.88, blue: 1.0)
    static let blue = Color(red: 0.28, green: 0.50, blue: 1.0)
    static let navy = Color(red: 0.05, green: 0.09, blue: 0.20)
    static let deep = Color(red: 0.08, green: 0.14, blue: 0.30)
    static let gradient = LinearGradient(colors: [cyan, blue], startPoint: .leading, endPoint: .trailing)
    static let glow = LinearGradient(colors: [cyan.opacity(0.55), blue.opacity(0.05)], startPoint: .top, endPoint: .bottom)
    static let card = LinearGradient(colors: [deep, navy], startPoint: .topLeading, endPoint: .bottomTrailing)

    static var unit: String { Units.miles ? "mi/kWh" : "km/kWh" }
    static func value(_ kmPerKWh: Double) -> Double { Units.displayDistance(km: kmPerKWh) }

    static let spots: [(name: String, symbol: String)] = [
        ("Home", "house.fill"), ("Public", "ev.charger.fill"), ("Fast", "bolt.horizontal.fill"),
    ]
    static func symbol(for spot: String) -> String { spots.first { $0.name == spot }?.symbol ?? "bolt.fill" }
}

// MARK: - The electric side of the log

/// Efficiency, price and energy charts plus totals, in the electric look.
struct ElectricLogSection: View {
    let cars: [Car]
    let since: Date
    @State private var chart = "efficiency"
    @State private var grow = 0.0

    private var charges: [FuelEntry] { cars.flatMap(\.sortedCharges).filter { $0.date >= since } }

    var body: some View {
        VStack(spacing: 10) {
            chartCard
            stats
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach([("efficiency", Volt.unit), ("speed", "Speed"), ("price", "Price"), ("energy", "kWh")], id: \.0) { key, title in
                    Button { withAnimation(.snappy) { chart = key } } label: {
                        Text(title)
                            .font(.rounded(12, .bold))
                            .foregroundStyle(chart == key ? Volt.navy : .white.opacity(0.75))
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(chart == key ? AnyShapeStyle(Volt.gradient) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Image(systemName: "bolt.fill")
                    .font(.rounded(16, .bold))
                    .foregroundStyle(Volt.gradient)
                    .shadow(color: Volt.cyan.opacity(0.8), radius: 6)
            }
            headline
            if chart == "speed" {
                ChargeSpeedChart(charges: charges.filter { $0.averageKW != nil && $0.batteryFrom != nil })
                    .frame(height: 190)
            } else {
            Chart {
                switch chart {
                case "price":
                    ForEach(charges.filter { $0.pricePerKWh != nil }.reversed()) { c in
                        AreaMark(x: .value("Date", c.date), y: .value("Price", (c.pricePerKWh ?? 0) * grow))
                            .foregroundStyle(Volt.glow).interpolationMethod(.catmullRom)
                        LineMark(x: .value("Date", c.date), y: .value("Price", (c.pricePerKWh ?? 0) * grow))
                            .foregroundStyle(Volt.gradient).interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                case "energy":
                    ForEach(charges) { c in
                        BarMark(x: .value("Month", c.date, unit: .month), y: .value("kWh", c.kWh * grow))
                            .foregroundStyle(by: .value("Where", c.chargeSpot.isEmpty ? "Other" : c.chargeSpot))
                            .cornerRadius(5)
                    }
                default:
                    ForEach(cars.flatMap(\.efficiencyPoints).filter { $0.date >= since }.sorted { $0.date < $1.date }, id: \.self) { p in
                        AreaMark(x: .value("Date", p.date), y: .value(Volt.unit, Volt.value(p.kmPerKWh) * grow))
                            .foregroundStyle(Volt.glow).interpolationMethod(.catmullRom)
                        LineMark(x: .value("Date", p.date), y: .value(Volt.unit, Volt.value(p.kmPerKWh) * grow))
                            .foregroundStyle(Volt.gradient).interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        PointMark(x: .value("Date", p.date), y: .value(Volt.unit, Volt.value(p.kmPerKWh) * grow))
                            .symbol {
                                Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(Volt.cyan)
                            }
                    }
                }
            }
            .chartForegroundStyleScale(domain: ["Home", "Public", "Fast", "Other"],
                                       range: [Volt.cyan, Volt.blue, Color(red: 0.55, green: 0.45, blue: 1.0), Color.white.opacity(0.4)])
            .chartLegend(chart == "energy" ? .visible : .hidden)
            .chartXAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.6))
                }
            }
            .shadow(color: Volt.cyan.opacity(0.45), radius: 8)
            .growIn($grow, key: chart)
            .frame(height: 160)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Volt.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Volt.gradient.opacity(0.5), lineWidth: 1))
        .shadow(color: Volt.blue.opacity(0.25), radius: 14, y: 6)
    }

    @ViewBuilder
    private var headline: some View {
        switch chart {
        case "price":
            let prices = charges.compactMap(\.pricePerKWh)
            line("Average price", prices.isEmpty ? "-" : Units.money(prices.reduce(0, +) / Double(prices.count)), "per kWh",
                 prices.isEmpty ? "Add the cost to your charges" : "Low \(Units.money(prices.min()!)) · High \(Units.money(prices.max()!))")
        case "speed":
            let speeds = charges.compactMap(\.averageKW)
            if speeds.isEmpty {
                line("Charging speed", "-", "kW", "Add how long a charge took to see its speed")
            } else {
                line("Fastest charge", Units.number(speeds.max()!, digits: 0), "kW",
                     "Average \(Units.number(speeds.reduce(0, +) / Double(speeds.count), digits: 1)) kW · one bar per charge")
            }
        case "energy":
            let total = charges.reduce(0) { $0 + $1.kWh }
            line("Energy added", Units.number(total), "kWh", "\(charges.count) charging \(charges.count == 1 ? "session" : "sessions")")
        default:
            let points = cars.flatMap(\.efficiencyPoints).filter { $0.date >= since }
            if points.isEmpty {
                line("Efficiency", "-", Volt.unit, "Needs two charges with the mileage")
            } else {
                let avg = points.map { Volt.value($0.kmPerKWh) }.reduce(0, +) / Double(points.count)
                line("Average efficiency", Units.number(avg, digits: 1), Volt.unit, "Charge to charge")
            }
        }
    }

    private func line(_ label: String, _ value: String, _ unit: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.rounded(11, .semibold)).foregroundStyle(.white.opacity(0.6))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.rounded(28, .bold)).monospacedDigit()
                    .foregroundStyle(Volt.gradient)
                    .shadow(color: Volt.cyan.opacity(0.6), radius: 6)
                Text(unit).font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.7))
            }
            Text(note).font(.rounded(11)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private var stats: some View {
        let cost = charges.compactMap(\.totalCost).reduce(0, +)
        let kWh = charges.reduce(0) { $0 + $1.kWh }
        let homeKWh = charges.filter { $0.chargeSpot == "Home" }.reduce(0) { $0 + $1.kWh }
        let km = cars.reduce(0) { $0 + CostBook.distanceKm($1, from: since, to: Date()) }
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                stat("bolt.fill", "\(Units.number(kWh)) kWh", "Energy")
                stat("creditcard.fill", Units.money(cost), "Charging cost")
                stat("road.lanes", km > 0 && cost > 0 ? Units.money(cost / Units.displayDistance(km: km)) : "-", "Cost / \(Units.distanceUnit)")
            }
            HStack(spacing: 10) {
                stat("ev.charger.fill", "\(charges.count)", "Sessions")
                stat("house.fill", kWh > 0 ? "\(Int((homeKWh / kWh * 100).rounded()))%" : "-", "Charged at home")
                stat("battery.100percent.bolt", charges.isEmpty ? "-" : "\(Units.number(kWh / Double(charges.count), digits: 1)) kWh", "Avg session")
            }
        }
    }

    private func stat(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.rounded(11, .bold)).foregroundStyle(Volt.cyan)
                Text(value).font(.rounded(14, .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(label).font(.rounded(10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Volt.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Volt.cyan.opacity(0.25), lineWidth: 1))
    }
}

/// One charging session in the log: a dark card with a glowing battery bar.
struct ChargeCard: View {
    let entry: FuelEntry
    var showCar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: Volt.symbol(for: entry.chargeSpot))
                    .font(.rounded(14, .bold))
                    .foregroundStyle(Volt.navy)
                    .frame(width: 30, height: 30)
                    .background(Volt.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: Volt.cyan.opacity(0.6), radius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    if showCar, let car = entry.car { Text(car.title).font(.rounded(11, .bold)).foregroundStyle(Volt.cyan) }
                    Text(entry.station.isEmpty ? (entry.chargeSpot.isEmpty ? "Charge" : "\(entry.chargeSpot) charge") : entry.station)
                        .font(.rounded(14, .bold)).lineLimit(1)
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.rounded(11)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let cost = entry.totalCost { Text(Units.money(cost)).font(.rounded(14, .bold)) }
                    Text("\(Units.number(entry.kWh, digits: 1)) kWh").font(.rounded(11, .semibold)).foregroundStyle(Volt.cyan)
                }
            }
            if let from = entry.batteryFrom, let to = entry.batteryTo {
                HStack(spacing: 8) {
                    Text("\(from)%").font(.rounded(11, .bold)).foregroundStyle(.white.opacity(0.7))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.1))
                            Capsule().fill(.white.opacity(0.22))
                                .frame(width: geo.size.width * CGFloat(from) / 100)
                            Capsule().fill(Volt.gradient)
                                .frame(width: geo.size.width * CGFloat(max(0, to - from)) / 100)
                                .offset(x: geo.size.width * CGFloat(from) / 100)
                                .shadow(color: Volt.cyan.opacity(0.8), radius: 5)
                        }
                    }
                    .frame(height: 8)
                    Text("\(to)%").font(.rounded(11, .bold)).foregroundStyle(Volt.cyan)
                }
            }
            HStack(spacing: 6) {
                if let km = entry.odometerKm { InfoChip(text: Format.distance(km: km), onDark: true) } else {
                    InfoChip(text: "Add mileage", symbol: "exclamationmark.circle.fill", onDark: true)
                }
                if let price = entry.pricePerKWh { InfoChip(text: "\(Units.money(price))/kWh", onDark: true) }
                if let kW = entry.averageKW { InfoChip(text: "\(Units.number(kW, digits: kW < 20 ? 1 : 0)) kW", symbol: "bolt.fill", onDark: true) }
                if entry.receipt != nil { InfoChip(text: "Receipt", symbol: "doc.text.fill", onDark: true) }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(Volt.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Volt.gradient.opacity(0.45), lineWidth: 1))
        .shadow(color: Volt.blue.opacity(0.2), radius: 8, y: 3)
    }
}

// MARK: - The charge form

struct ChargeEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: FuelEntry?

    @State private var date = Date()
    @State private var odometer = ""
    @State private var kWh = ""
    @State private var total = ""
    @State private var perKWh = ""
    @State private var spot = "Home"
    @State private var station = ""
    @State private var notes = ""
    @State private var trackBattery = true
    @State private var from = 20.0
    @State private var to = 80.0
    @State private var confirmDelete = false
    @State private var receipt: Data?
    @State private var scanning = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var readNote: String?
    @State private var hours = ""
    @State private var minutes = ""

    private var energy: Double? {
        if let k = parseNumber(kWh), k > 0 { return k }
        if let t = parseNumber(total), let p = parseNumber(perKWh), p > 0 { return t / p }
        if trackBattery, let size = car.batteryKWh, to > from { return size * (to - from) / 100 }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Hero: the battery going up.
                    VStack(spacing: 12) {
                        HStack {
                            Image(systemName: "bolt.fill").foregroundStyle(Volt.gradient).shadow(color: Volt.cyan, radius: 6)
                            Text(car.title).font(.rounded(15, .bold))
                            Spacer()
                            Toggle("Battery %", isOn: $trackBattery.animation()).labelsHidden().tint(Volt.cyan)
                        }
                        if trackBattery {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(Int(from))%").font(.rounded(30, .bold)).foregroundStyle(.white.opacity(0.7))
                                Image(systemName: "arrow.right").foregroundStyle(Volt.cyan)
                                Text("\(Int(to))%").font(.rounded(30, .bold)).foregroundStyle(Volt.gradient)
                                    .shadow(color: Volt.cyan.opacity(0.7), radius: 8)
                                Spacer()
                            }
                            VStack(spacing: 4) {
                                slider("Started at", value: $from, range: 0...99)
                                slider("Charged to", value: $to, range: 1...100)
                            }
                        } else {
                            Text("Turn on to track the battery before and after").font(.rounded(12)).foregroundStyle(.white.opacity(0.6))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(Volt.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Volt.gradient.opacity(0.5), lineWidth: 1))
                    .onChange(of: from) { _, new in if to <= new { to = min(100, new + 1) } }
                    .onChange(of: to) { _, new in if from >= new { from = max(0, new - 1) } }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Date & Time").font(.rounded(16, .semibold))
                            Spacer()
                            DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute).labelsHidden()
                        }
                        OdometerField(label: "Odometer", text: $odometer, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
                        MileageNote(car: car, text: odometer, date: date, excluding: entry)
                    }
                    .formCard()

                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Where")
                        HStack(spacing: 8) {
                            ForEach(Volt.spots, id: \.name) { s in
                                CheckChip(title: s.name, symbol: s.symbol, selected: spot == s.name) { spot = s.name }
                            }
                        }
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FormLabel("Energy added")
                                HStack(spacing: 4) {
                                    TextField(energy.map { Units.number($0, digits: 1) } ?? "0.0", text: $kWh).keyboardType(.decimalPad).fixedSize()
                                    Text("kWh").foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }
                                .font(.rounded(17)).formBox()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FormLabel("Price per kWh")
                                HStack(spacing: 2) {
                                    Text("$")
                                    TextField("0.00", text: $perKWh).keyboardType(.decimalPad).fixedSize()
                                    Spacer(minLength: 0)
                                }
                                .font(.rounded(17)).formBox()
                            }
                        }
                        FormLabel("Total paid")
                        HStack(spacing: 2) {
                            Text("$").font(.rounded(22, .semibold))
                            TextField("0.00", text: $total).keyboardType(.decimalPad).font(.rounded(22, .semibold))
                        }
                        .formBox(minHeight: 52)
                        FormLabel("How long it charged")
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                TextField("0", text: $hours).keyboardType(.numberPad).fixedSize()
                                Text("hr").foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                            }
                            .font(.rounded(17)).formBox()
                            HStack(spacing: 4) {
                                TextField("0", text: $minutes).keyboardType(.numberPad).fixedSize()
                                Text("min").foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                            }
                            .font(.rounded(17)).formBox()
                            if let kW = speed {
                                Text("\(Units.number(kW, digits: kW < 20 ? 1 : 0)) kW")
                                    .font(.rounded(15, .bold)).foregroundStyle(Volt.blue)
                            }
                        }
                        Text(car.batteryKWh == nil
                             ? "Fill any two of energy, price and total. Add the battery size on the vehicle to work out energy from the %."
                             : "Leave energy empty and it's worked out from the battery %.")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    .formCard()

                    // The receipt: a screenshot from the charging app, or a scan.
                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Receipt")
                        if let receipt, let image = UIImage(data: receipt) {
                            HStack(spacing: 12) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 49, height: 66)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 4) {
                                    if let readNote { Text(readNote).font(.rounded(12)).foregroundStyle(.secondary) }
                                    Button("Remove", role: .destructive) { self.receipt = nil; readNote = nil }.font(.rounded(15, .semibold))
                                }
                                Spacer()
                            }
                        } else {
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                receiptRow("photo.on.rectangle", "Add a screenshot or photo", "From the charging app or an email")
                            }
                            .buttonStyle(.plain)
                            if ReceiptScannerView.isAvailable {
                                Button { scanning = true } label: {
                                    receiptRow("doc.viewfinder", "Scan a paper receipt", "Or the charger's screen")
                                }
                                .buttonStyle(.plain)
                            }
                            Text("The kWh and total are filled in from it. Home charging has no receipt; it's on your electric bill.")
                                .font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    }
                    .formCard()

                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Charger and notes")
                        HStack(spacing: 10) {
                            Image(systemName: "ev.charger.fill").foregroundStyle(.secondary)
                            TextField(spot == "Home" ? "Like Garage charger" : "Like Electrify America", text: $station)
                        }
                        .font(.rounded(17)).formBox()
                        TextField("Optional notes", text: $notes, axis: .vertical).font(.rounded(16)).formBox()
                    }
                    .formCard()

                    if entry != nil {
                        Button("Delete this charge", role: .destructive) { confirmDelete = true }
                            .font(.rounded(15, .semibold)).frame(maxWidth: .infinity).padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.hubBackground)
            .saveBar(entry == nil ? "Save Charge" : "Save Changes", enabled: energy != nil, action: save)
            .navigationTitle(entry == nil ? "New Charge" : "Edit Charge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear(perform: load)
            .onChange(of: total) { _, _ in fillPrice() }
            .onChange(of: kWh) { _, _ in fillPrice() }
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                    receipt = ReceiptScannerView.shrink(image)
                    apply(ChargeReceipt.read(await ChargeReceipt.lines(in: image)))
                }
            }
            .sheet(isPresented: $scanning) {
                ReceiptScannerView(onText: { lines in
                    scanning = false
                    if !lines.isEmpty { apply(ChargeReceipt.read(lines)) }
                }, onImage: { receipt = $0 })
                .ignoresSafeArea()
            }
            .confirmationDialog("Delete this charge?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry {
                        MileageReminder.cancel(entry)
                        context.delete(entry)
                        try? context.save()
                    }
                    dismiss()
                }
            }
        }
    }

    private func receiptRow(_ symbol: String, _ title: String, _ note: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.rounded(18)).foregroundStyle(Volt.blue).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.rounded(15, .semibold))
                Text(note).font(.rounded(12)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.rounded(12, .semibold)).foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .formBox()
    }

    private func apply(_ found: ChargeReceipt.Found) {
        var parts: [String] = []
        if let k = found.kWh { kWh = numberText(k, digits: 2); parts.append("kWh") }
        if let p = found.perKWh { perKWh = numberText(p, digits: 2); autoPrice = false; parts.append("price") }
        if let t = found.total { total = numberText(t, digits: 2); parts.append("total") }
        if let m = found.minutes {
            hours = m >= 60 ? String(m / 60) : ""
            minutes = m % 60 > 0 ? String(m % 60) : ""
            parts.append("time")
        }
        if let name = found.network, station.isEmpty {
            station = name
            if spot == "Home" { spot = name.contains("Super") || name.contains("Electrify") || name.contains("EVgo") ? "Fast" : "Public" }
        }
        readNote = parts.isEmpty ? "Couldn't read the numbers. Type them in." : "Read the " + parts.joined(separator: ", ") + ". Check them."
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).font(.rounded(12)).foregroundStyle(.white.opacity(0.7)).frame(width: 78, alignment: .leading)
            Slider(value: value, in: range, step: 1).tint(Volt.cyan)
        }
    }

    private var totalMinutes: Int? {
        let m = (Int(hours) ?? 0) * 60 + (Int(minutes) ?? 0)
        return m > 0 ? m : nil
    }

    /// Average speed, from the energy and the time.
    private var speed: Double? {
        guard let m = totalMinutes, let energy else { return nil }
        return energy / (Double(m) / 60)
    }

    @State private var autoPrice = false
    private func fillPrice() {
        if let t = parseNumber(total), let k = parseNumber(kWh), k > 0, perKWh.isEmpty || autoPrice {
            perKWh = numberText(t / k, digits: 2)
            autoPrice = true
        }
    }

    private func load() {
        spot = car.sortedCharges.first?.chargeSpot.nilIfEmpty ?? "Home"
        guard let entry else { return }
        date = entry.date
        odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
        kWh = numberText(entry.kWh, digits: 1)
        total = numberText(entry.totalCost, digits: 2)
        perKWh = numberText(entry.pricePerKWh, digits: 2)
        spot = entry.chargeSpot.isEmpty ? "Home" : entry.chargeSpot
        station = entry.station
        notes = entry.notes
        receipt = entry.receipt
        if let m = entry.chargeMinutes {
            hours = m >= 60 ? String(m / 60) : ""
            minutes = m % 60 > 0 ? String(m % 60) : ""
        }
        trackBattery = entry.batteryFrom != nil
        from = Double(entry.batteryFrom ?? 20)
        to = Double(entry.batteryTo ?? 80)
    }

    private func save() {
        guard let energy else { return }
        let target = entry ?? FuelEntry(liters: 0)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        target.kind = "charge"
        target.date = date
        target.liters = 0
        target.kWh = energy
        var cost = parseNumber(total)
        if cost == nil, let p = parseNumber(perKWh) { cost = p * energy }
        target.totalCost = cost
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        target.chargeSpot = spot
        target.station = station.trimmingCharacters(in: .whitespaces)
        target.notes = notes
        target.receipt = receipt
        target.chargeMinutes = totalMinutes
        target.batteryFrom = trackBattery ? Int(from) : nil
        target.batteryTo = trackBattery ? Int(to) : nil
        target.fullTank = trackBattery ? to >= 95 : true
        target.needsSync = false
        car.noteOdometer(target.odometerKm)
        MileageReminder.update(target)
        try? context.save()
        dismiss()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Reads kWh, price per kWh, total and the network from a charging receipt.
enum ChargeReceipt {
    struct Found {
        var kWh: Double?
        var perKWh: Double?
        var total: Double?
        var network: String?
        var minutes: Int?
    }

    /// The text in a screenshot or photo.
    static func lines(in image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                try? VNImageRequestHandler(cgImage: cg).perform([request])
                done.resume(returning: (request.results ?? []).compactMap { $0.topCandidates(1).first?.string })
            }
        }
    }

    static func read(_ lines: [String]) -> Found {
        var found = Found()
        let upper = lines.map { $0.uppercased() }
        func number(_ pattern: String, in text: String) -> Double? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
            return Double(text[range].replacingOccurrences(of: ",", with: ""))
        }
        for (i, line) in upper.enumerated() {
            let next = i + 1 < upper.count ? upper[i + 1] : ""
            if found.perKWh == nil {
                // "$0.48/KWH", "0.43 PER KWH"
                found.perKWh = number(#"\$?\s*(\d+\.\d{2,3})\s*(/|PER)\s*KWH"#, in: line)
            }
            if found.kWh == nil {
                // "52.341 KWH", "ENERGY 52.3 KWH", "KWH DELIVERED 52.3"
                found.kWh = number(#"(\d+(?:\.\d+)?)\s*KWH\b(?!\s*/)"#, in: line)
                    ?? (line.contains("KWH") || line.contains("ENERGY") ? number(#"(\d+\.\d+)"#, in: line + " " + next) : nil)
                if let k = found.kWh, let p = found.perKWh, abs(k - p) < 0.001 { found.kWh = nil }
            }
            if found.total == nil, line.range(of: #"\b(TOTAL|AMOUNT|CHARGED|PAID|SESSION COST)\b"#, options: .regularExpression) != nil,
               !line.contains("KWH") {
                found.total = number(#"\$\s*(\d+\.\d{2})\b"#, in: line + " " + next) ?? number(#"(\d+\.\d{2})\b"#, in: line + " " + next)
            }
        }
        // "DURATION 0:42", "42 MIN", "1 HR 5 MIN", "TIME 01:12:30"
        for line in upper where found.minutes == nil {
            if line.contains("DURATION") || line.contains("TIME") || line.contains("CHARGING") {
                if let regex = try? NSRegularExpression(pattern: #"(\d{1,2}):(\d{2})(?::(\d{2}))?"#),
                   let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let h = Range(m.range(at: 1), in: line), let mm = Range(m.range(at: 2), in: line) {
                    found.minutes = (Int(line[h]) ?? 0) * 60 + (Int(line[mm]) ?? 0)
                }
            }
            if found.minutes == nil, let regex = try? NSRegularExpression(pattern: #"(?:(\d+)\s*(?:HR|HRS|HOUR|HOURS|H)\s*)?(\d+)\s*(?:MIN|MINS|MINUTES)\b"#),
               let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                let h = Range(m.range(at: 1), in: line).flatMap { Int(line[$0]) } ?? 0
                let mm = Range(m.range(at: 2), in: line).flatMap { Int(line[$0]) } ?? 0
                if h + mm > 0 { found.minutes = h * 60 + mm }
            }
        }
        let networks = ["TESLA": "Tesla Supercharger", "SUPERCHARGER": "Tesla Supercharger", "ELECTRIFY AMERICA": "Electrify America",
                        "CHARGEPOINT": "ChargePoint", "EVGO": "EVgo", "BLINK": "Blink", "SHELL RECHARGE": "Shell Recharge",
                        "IONNA": "IONNA", "RIVIAN": "Rivian Adventure Network", "FLO": "FLO", "MERCEDES": "Mercedes-Benz Charging"]
        let text = upper.joined(separator: " ")
        found.network = networks.first { text.contains($0.key) }?.value
        if found.total == nil, let k = found.kWh, let p = found.perKWh { found.total = (k * p * 100).rounded() / 100 }
        if found.kWh == nil, let t = found.total, let p = found.perKWh, p > 0 { found.kWh = (t / p * 100).rounded() / 100 }
        return found
    }
}

// MARK: - Mileage only

/// A mileage reading with no cost, so the odometer (and economy) stays right.
struct OdometerEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: FuelEntry?

    @State private var date = Date()
    @State private var odometer = ""
    @State private var notes = ""
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Date").font(.rounded(16, .semibold))
                            Spacer()
                            DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                        }
                        OdometerField(label: "Odometer", text: $odometer, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
                        MileageNote(car: car, text: odometer, date: date, excluding: entry, required: true)
                        TextField("Optional note, like \"Road trip start\"", text: $notes, axis: .vertical).font(.rounded(16)).formBox()
                    }
                    .formCard()
                    Text("Just the mileage, no cost. It keeps the odometer, cost per mile and reminders up to date.")
                        .font(.rounded(13)).foregroundStyle(.secondary).padding(.horizontal, 4)
                    if entry != nil {
                        Button("Delete this reading", role: .destructive) { confirmDelete = true }
                            .font(.rounded(15, .semibold)).frame(maxWidth: .infinity).padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Color.hubBackground)
            .saveBar("Save Mileage", enabled: parseNumber(odometer) != nil, action: save)
            .navigationTitle(entry == nil ? "Mileage Only" : "Edit Mileage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard let entry else { return }
                date = entry.date
                odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
                notes = entry.notes
            }
            .confirmationDialog("Delete this reading?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry { context.delete(entry); try? context.save() }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        guard let value = parseNumber(odometer) else { return }
        let target = entry ?? FuelEntry(liters: 0)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        target.kind = "odometer"
        target.date = date
        target.liters = 0
        target.totalCost = nil
        target.odometerKm = Units.km(fromDisplay: value)
        target.notes = notes
        target.needsSync = false
        car.noteOdometer(target.odometerKm)
        try? context.save()
        dismiss()
    }
}

/// A mileage-only reading in the log.
struct OdometerCard: View {
    let entry: FuelEntry
    var showCar = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .foregroundStyle(Color.brand)
                .frame(width: 28, height: 28)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                if showCar, let car = entry.car { Text(car.title).font(.rounded(11, .bold)).foregroundStyle(Color.brand) }
                Text(entry.odometerKm.map { Format.distance(km: $0) } ?? "Mileage").font(.rounded(14, .bold))
                Text(entry.notes.isEmpty ? entry.date.formatted(date: .abbreviated, time: .omitted)
                     : "\(entry.date.formatted(date: .abbreviated, time: .omitted)) · \(entry.notes)")
                    .font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("Mileage only").font(.rounded(10, .semibold)).foregroundStyle(.secondary)
        }
        .card(padding: 12, radius: 18)
    }
}

// MARK: - Fix it later, and readings that don't add up

/// Under an odometer box: "add it later" when empty, a warning when the
/// number doesn't fit the readings around it.
struct MileageNote: View {
    let car: Car
    let text: String
    let date: Date
    let excluding: FuelEntry?
    var required = false

    var body: some View {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            if !required {
                Label("No reading handy? Save without it and you'll get a reminder to add it later.", systemImage: "clock.arrow.circlepath")
                    .font(.rounded(12)).foregroundStyle(.secondary)
            }
        } else if let value = parseNumber(text), let warning = MileageCheck.warning(car: car, km: Units.km(fromDisplay: value), date: date, excluding: excluding) {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.rounded(12, .semibold)).foregroundStyle(Color.important)
        }
    }
}

enum MileageCheck {
    /// Why a reading looks wrong, or nil when it fits.
    static func warning(car: Car, km: Double, date: Date, excluding: FuelEntry?) -> String? {
        var readings: [(Date, Double)] = (car.fuelings ?? []).filter { $0 !== excluding }.compactMap { f in f.odometerKm.map { (f.date, $0) } }
        readings += (car.services ?? []).compactMap { s in s.odometerKm.map { (s.date, $0) } }
        let before = readings.filter { $0.0 < date }.max { $0.0 < $1.0 }
        let after = readings.filter { $0.0 > date }.min { $0.0 < $1.0 }
        if let before, km < before.1 - 1 {
            return "That's lower than \(Format.distance(km: before.1)) on \(before.0.formatted(date: .abbreviated, time: .omitted)). Check the number."
        }
        if let after, km > after.1 + 1 {
            return "That's higher than \(Format.distance(km: after.1)) on \(after.0.formatted(date: .abbreviated, time: .omitted)), which came later."
        }
        if let before {
            let days = max(1, date.timeIntervalSince(before.0) / 86_400)
            if (km - before.1) / days > 1_600 {
                return "That's \(Format.distance(km: km - before.1)) since \(before.0.formatted(date: .abbreviated, time: .omitted)). Double-check it."
            }
        }
        return nil
    }
}

/// The next-day reminder to add a missing mileage reading.
enum MileageReminder {
    static func id(_ entry: FuelEntry) -> String { "mileage-\(entry.id)" }

    /// Schedule it when the reading is missing, clear it when it's there.
    static func update(_ entry: FuelEntry) {
        if entry.odometerKm == nil, !entry.isOdometerOnly, CarAlerts.isOn(.reminders) {
            let what = entry.isCharge ? "charge" : "fill-up"
            let place = entry.station.isEmpty ? "" : " at \(entry.station)"
            Notifier.now(id: id(entry), title: "Add the mileage",
                         body: "Your \(what)\(place) on \(entry.date.formatted(date: .abbreviated, time: .omitted)) has no odometer reading yet. Add it so your numbers stay right.",
                         after: 24 * 3600)
        } else {
            cancel(entry)
        }
    }

    static func cancel(_ entry: FuelEntry) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(entry)])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id(entry)])
    }
}

/// At the top of the log: fill-ups and charges still missing their mileage.
struct MissingMileageBanner: View {
    let entries: [FuelEntry]
    let open: (FuelEntry) -> Void

    var body: some View {
        if let first = entries.first {
            Button { open(first) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gauge.with.dots.needle.bottom.50percent.badge.plus")
                        .font(.rounded(18, .semibold)).foregroundStyle(Color.important)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entries.count == 1 ? "1 entry needs its mileage" : "\(entries.count) entries need their mileage")
                            .font(.rounded(14, .bold))
                        Text("\(first.isCharge ? "Charge" : "Fill-up") on \(first.date.formatted(date: .abbreviated, time: .omitted)). Tap to add it.")
                            .font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.rounded(12, .semibold)).foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(Color.important.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - One charge

/// A charge's receipt page, in the electric look: energy, battery before and
/// after, what it added in range, the price, the receipt and delete.
struct ChargeDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var entry: FuelEntry
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var showReceipt = false

    private var efficiency: Double? {
        entry.car?.efficiencyPoints.first { $0.date == entry.date }?.kmPerKWh
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                receipt
                if let km = efficiency {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Efficiency since the last charge").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                            Text(Units.number(Volt.value(km), digits: 1)).font(.figure(34))
                            + Text(" \(Volt.unit)").font(.rounded(14)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "bolt.fill").font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Volt.gradient).shadow(color: Volt.cyan.opacity(0.7), radius: 6)
                    }
                    .card()
                }
                if !entry.notes.isEmpty { Text(entry.notes).font(.rounded(13)).card() }
                if let data = entry.receipt, let image = UIImage(data: data) {
                    Button { showReceipt = true } label: {
                        HStack(spacing: 10) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 46, height: 59).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text("Receipt").font(.rounded(14, .bold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showReceipt) { ScrollView { Image(uiImage: image).resizable().scaledToFit().padding() } }
                }
                Button("Delete this charge", role: .destructive) { confirmDelete = true }
                    .font(.rounded(13, .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
            }
            .padding(16)
        }
        .background(
            LinearGradient(colors: [Volt.cyan.opacity(0.18), Color.hubBackground], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
        .navigationTitle("Charge")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            if let car = entry.car { ChargeEditView(car: car, entry: entry) }
        }
        .confirmationDialog("Delete this charge?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                MileageReminder.cancel(entry)
                context.delete(entry)
                try? context.save()
                dismiss()
            }
        }
    }

    /// The charge drawn as a glowing receipt.
    private var receipt: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Charge").font(.rounded(24, .bold))
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.rounded(13)).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Image(systemName: Volt.symbol(for: entry.chargeSpot))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Volt.navy)
                    .frame(width: 46, height: 46)
                    .background(Volt.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: Volt.cyan.opacity(0.7), radius: 8)
            }
            if let from = entry.batteryFrom, let to = entry.batteryTo {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(from)%").font(.rounded(22, .bold)).foregroundStyle(.white.opacity(0.7))
                        Image(systemName: "arrow.right").foregroundStyle(Volt.cyan)
                        Text("\(to)%").font(.rounded(22, .bold)).foregroundStyle(Volt.gradient)
                            .shadow(color: Volt.cyan.opacity(0.7), radius: 6)
                        Spacer()
                        Text("+\(to - from)%").font(.rounded(13, .bold)).foregroundStyle(Volt.cyan)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.1))
                            Capsule().fill(.white.opacity(0.22)).frame(width: geo.size.width * CGFloat(from) / 100)
                            Capsule().fill(Volt.gradient)
                                .frame(width: geo.size.width * CGFloat(max(0, to - from)) / 100)
                                .offset(x: geo.size.width * CGFloat(from) / 100)
                                .shadow(color: Volt.cyan.opacity(0.8), radius: 6)
                        }
                    }
                    .frame(height: 12)
                }
            }
            VStack(spacing: 10) {
                row("Where", [entry.chargeSpot, entry.station].filter { !$0.isEmpty }.joined(separator: " · ").nilIfEmpty ?? "-")
                row("Energy added", "\(Units.number(entry.kWh, digits: 1)) kWh")
                if let size = entry.car?.batteryKWh, size > 0 {
                    row("Battery size", "\(Units.number(size, digits: 0)) kWh (\(Int((entry.kWh / size * 100).rounded()))% of it)")
                }
                if let avg = entry.car?.averageKmPerKWh {
                    row("Range added", "About \(Format.distance(km: entry.kWh * avg))")
                }
                if let price = entry.pricePerKWh { row("Price", "\(Units.money(price)) per kWh") }
                if let m = entry.chargeMinutes, let kW = entry.averageKW {
                    row("Time and speed", "\(m >= 60 ? "\(m / 60) hr " : "")\(m % 60 > 0 ? "\(m % 60) min" : "") · \(Units.number(kW, digits: kW < 20 ? 1 : 0)) kW average")
                }
                row("Odometer", entry.odometerKm.map { Format.distance(km: $0) } ?? "Not added yet")
            }
            Rectangle().fill(Volt.gradient.opacity(0.5)).frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text("Total").font(.rounded(15)).foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(entry.totalCost.map(Units.money) ?? "Not added").font(.rounded(34, .bold))
                    .foregroundStyle(Volt.gradient).shadow(color: Volt.cyan.opacity(0.5), radius: 8)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Volt.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Volt.gradient.opacity(0.55), lineWidth: 1))
        .shadow(color: Volt.blue.opacity(0.3), radius: 16, y: 8)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.rounded(14)).foregroundStyle(.white.opacity(0.6))
            Spacer()
            Text(value).font(.rounded(14, .semibold)).multilineTextAlignment(.trailing)
        }
    }
}


// MARK: - Charging speed

/// One bar per charge, oldest to newest, showing how fast it charged.
/// A dashed line marks the average, and tapping a bar tells you about it.
struct ChargeSpeedChart: View {
    let charges: [FuelEntry]
    @State private var picked: Int?
    @State private var glow = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Oldest first, so the newest charge sits on the right.
    private var ordered: [FuelEntry] { charges.sorted { $0.date < $1.date } }
    private var average: Double {
        let kW = charges.compactMap(\.averageKW)
        return kW.isEmpty ? 0 : kW.reduce(0, +) / Double(kW.count)
    }
    private var top: Double { max(12, (charges.compactMap(\.averageKW).max() ?? 10) * 1.15) }

    /// Bars sit on a number line, so they need a set width to show up.
    private func barWidth(_ count: Int) -> CGFloat { max(6, min(24, 220 / CGFloat(max(count, 1)))) }

    /// About four dates under the chart: the first, the newest and a couple
    /// between, so they don't run into each other.
    private func showsLabel(_ i: Int, count: Int) -> Bool {
        if count <= 4 || i == count - 1 || i == 0 { return true }
        let step = max(2, Int((Double(count) / 3).rounded()))
        return i % step == 0 && count - 1 - i >= step / 2 + 1
    }

    private func color(_ spot: String) -> Color {
        switch spot {
        case "Fast": return Volt.cyan
        case "Public": return Volt.blue
        default: return Color(red: 0.36, green: 0.55, blue: 1.0)
        }
    }

    var body: some View {
        if charges.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 30)).foregroundStyle(Volt.gradient)
                Text("Add how long a charge took, and its speed shows here.")
                    .font(.rounded(12)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let list = ordered
            let newest = list.count - 1
            VStack(alignment: .leading, spacing: 8) {
                // What the tapped bar is, or a short legend.
                Group {
                    if let picked, list.indices.contains(picked) {
                        let c = list[picked]
                        HStack(spacing: 6) {
                            Image(systemName: Volt.symbol(for: c.chargeSpot)).foregroundStyle(color(c.chargeSpot))
                            Text("\(c.date.formatted(.dateTime.month(.abbreviated).day())) · \(c.chargeSpot.isEmpty ? "Charge" : c.chargeSpot) · \(Units.number(c.averageKW ?? 0, digits: (c.averageKW ?? 0) < 20 ? 1 : 0)) kW · \(c.batteryFrom ?? 0)% to \(c.batteryTo ?? 100)%")
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    } else {
                        HStack(spacing: 12) {
                            ForEach(["Home", "Public", "Fast"], id: \.self) { spot in
                                HStack(spacing: 4) {
                                    Circle().fill(color(spot)).frame(width: 7, height: 7)
                                    Text(spot)
                                }
                            }
                            Spacer()
                            Text("Tap a bar")
                        }
                    }
                }
                .font(.rounded(11, .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(height: 16)

                Chart {
                    ForEach(Array(list.enumerated()), id: \.offset) { index, c in
                        BarMark(x: .value("Charge", index), yStart: .value("kW", 0), yEnd: .value("kW", c.averageKW ?? 0),
                                width: .fixed(barWidth(list.count)))
                            .foregroundStyle(color(c.chargeSpot).gradient)
                            .cornerRadius(5)
                            .opacity(picked == nil || picked == index ? 1 : 0.35)
                    }
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("Average \(Units.number(average, digits: 1)) kW")
                                .font(.rounded(10, .bold)).foregroundStyle(.white.opacity(0.85))
                        }
                }
                .chartXScale(domain: -0.6...(Double(newest) + 0.6))
                .chartYScale(domain: 0...top)
                .chartXAxis {
                    AxisMarks(values: Array(list.indices)) { value in
                        if let i = value.as(Int.self), list.indices.contains(i),
                           showsLabel(i, count: list.count) {
                            AxisValueLabel {
                                Text(list[i].date.formatted(.dateTime.month(.abbreviated).day()))
                            }
                            .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.08))
                        AxisValueLabel { Text("\(value.as(Int.self) ?? 0) kW") }.foregroundStyle(.white.opacity(0.6))
                    }
                }
                .shadow(color: Volt.cyan.opacity(0.5), radius: 6)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        if let plot = proxy.plotFrame {
                            let frame = geo[plot]
                            // A soft pulse on top of the newest charge.
                            if let kW = list[newest].averageKW,
                               let x = proxy.position(forX: newest), let y = proxy.position(forY: kW) {
                                Circle().fill(Volt.cyan.opacity(0.45))
                                    .frame(width: 22, height: 22).blur(radius: 6)
                                    .scaleEffect(glow ? 1.3 : 0.7)
                                    .overlay(Circle().fill(.white).frame(width: 7, height: 7))
                                    .position(x: frame.minX + x, y: frame.minY + y)
                                    .allowsHitTesting(false)
                            }
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                                .onTapGesture { location in
                                    guard let raw: Double = proxy.value(atX: location.x) else { return }
                                    let i = min(newest, max(0, Int(raw.rounded())))
                                    withAnimation(.snappy) { picked = picked == i ? nil : i }
                                }
                        }
                    }
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { glow = true }
            }
        }
    }
}
