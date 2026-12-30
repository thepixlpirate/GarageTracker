import SwiftUI
import UIKit

// Two PDFs from a vehicle's records:
//  • Service history: the specs and fluids a mechanic wants, then every job
//    with its shop and parts, and what it all cost.
//  • Resale report: a one-page summary for a buyer, with the photo, the
//    highlights, upgrades and a short maintenance timeline.
// Both are drawn with SwiftUI and saved as real (searchable) PDF pages.

enum ReportKind: String, CaseIterable {
    case service = "Service history"
    case resale = "Resale report"
}

/// The numbers both reports use, worked out once.
@MainActor
struct ReportFacts {
    let car: Car
    let options: ExportOptions
    let services: [ServiceEntry]          // oldest first
    let now = Date()

    init(car: Car, options: ExportOptions) {
        self.car = car
        self.options = options
        services = car.sortedServices.reversed().filter(options.keeps)
    }

    var fullTitle: String {
        let parts = [car.year.map(String.init), car.make, car.model, car.trim].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? car.title : parts.joined(separator: " ")
    }
    var shortTitle: String {
        let parts = [car.year.map(String.init), car.make, car.model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? car.title : parts.joined(separator: " ")
    }

    func distance(_ km: Double) -> String {
        "\(Units.number(Units.displayDistance(km: km))) \(Units.distanceUnit)"
    }

    var odometer: String? { car.odometerKm > 0 ? distance(car.odometerKm) : nil }

    var registrationEnds: Date? {
        car.currentDocuments.first { $0.kind == "registration" }?.endDate
    }

    var oilSpec: String? {
        let parts = [car.oilType, car.oilCapacity.isEmpty ? "" : "(\(car.oilCapacity))"].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    var tires: String? {
        guard !car.tireSize.isEmpty else { return nil }
        return car.tirePressure.isEmpty ? car.tireSize : "\(car.tireSize) (\(car.tirePressure) PSI)"
    }

    /// Average distance between jobs that have an odometer reading.
    var averageInterval: String? {
        let readings = services.compactMap(\.odometerKm).sorted()
        guard readings.count >= 2, let first = readings.first, let last = readings.last, last > first else { return nil }
        return distance((last - first) / Double(readings.count - 1))
    }

    var oilChanges: [ServiceEntry] { services.filter { $0.kind.localizedCaseInsensitiveContains("oil") } }
    var oilInterval: Double? {
        let readings = oilChanges.compactMap(\.odometerKm).sorted()
        guard readings.count >= 2, let first = readings.first, let last = readings.last, last > first else { return nil }
        return (last - first) / Double(readings.count - 1)
    }

    var mods: [ServiceEntry] { services.filter { $0.category == "mod" || $0.catalog.category == "mod" } }

    /// Lines for "Cost of owning", when the purchase is known.
    var ownership: [(String, String)]? {
        guard let bought = car.purchaseDate else { return nil }
        let end = car.soldDate ?? now
        var lines: [(String, String)] = []
        let month = { (d: Date) in d.formatted(.dateTime.month(.abbreviated).year()) }
        var boughtLine = month(bought)
        if options.prices, let price = car.purchasePrice { boughtLine += " for \(Units.money(price))" }
        if let km = car.purchaseOdometerKm { boughtLine += " at \(distance(km))" }
        lines.append(("Bought", boughtLine))
        if let sold = car.soldDate {
            var soldLine = month(sold)
            if options.prices, let price = car.soldPrice { soldLine += " for \(Units.money(price))" }
            if let km = car.soldOdometerKm { soldLine += " at \(distance(km))" }
            lines.append(("Sold", soldLine))
        }
        let months = max(1, Calendar.current.dateComponents([.month], from: bought, to: end).month ?? 1)
        lines.append(("Owned", months >= 12 ? "\(months / 12) yr\(months % 12 > 0 ? " \(months % 12) mo" : "")" : "\(months) mo"))
        if let from = car.purchaseOdometerKm {
            let to = car.soldOdometerKm ?? car.odometerKm
            if to > from { lines.append(("Driven", distance(to - from))) }
        }
        guard options.prices else { return lines }
        let running = CostBook.spends([car]).filter { $0.date >= bought && $0.date <= end }.reduce(0) { $0 + $1.amount }
        lines.append(("Fuel, upkeep and fees", Units.money(running)))
        if let price = car.purchasePrice {
            let total = price - (car.soldPrice ?? 0) + running
            var line = Units.money(total)
            line += " · about \(Units.money(total / Double(months)))/mo"
            if let from = car.purchaseOdometerKm {
                let driven = Units.displayDistance(km: (car.soldOdometerKm ?? car.odometerKm) - from)
                if driven > 0 { line += " · \(Units.money(total / driven))/\(Units.distanceUnit)" }
            }
            lines.append((car.soldDate == nil ? "Cost so far" : "True cost of owning", line))
        }
        return lines
    }

    var totalSpend: Double { services.compactMap(\.total).reduce(0, +) }
    var laborSpend: Double {
        services.flatMap(\.lineItems).filter { $0.name.localizedCaseInsensitiveContains("labor") }.reduce(0) { $0 + $1.total }
    }
    var partsSpend: Double {
        services.flatMap(\.lineItems).filter { !$0.name.localizedCaseInsensitiveContains("labor") }.reduce(0) { $0 + $1.total }
    }

    /// Distance per year since the start of its model year.
    var perYear: Double? {
        guard let year = car.year, car.odometerKm > 0,
              let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }
        let years = max(1, now.timeIntervalSince(start) / (365.25 * 86_400))
        return Units.displayDistance(km: car.odometerKm) / years
    }

    var nextOilDue: String? {
        guard let last = car.lastOilChange?.odometerKm, car.oilIntervalKm > 0 else { return nil }
        return "\(distance(last + car.oilIntervalKm)) (oil and filter)"
    }

    /// What was done, from the line items (with part numbers if asked) or notes.
    func detail(_ entry: ServiceEntry) -> (label: String, text: String)? {
        let items = entry.lineItems.filter { !$0.name.localizedCaseInsensitiveContains("labor") }
        if options.details, !items.isEmpty {
            let text = items.map { item in
                if options.partNumbers, let number = item.partNumber, !number.isEmpty { return "\(item.name) (\(number))" }
                return item.name
            }.joined(separator: ", ")
            return ("Parts", text)
        }
        if !entry.notes.isEmpty { return ("Notes", entry.notes) }
        return nil
    }

    func shop(_ entry: ServiceEntry) -> String {
        entry.diy ? "Owner (DIY)" : entry.shop.isEmpty ? "Not recorded" : entry.shop
    }

    var maskedVIN: String? {
        guard car.vin.count == 17 else { return car.vin.isEmpty ? nil : car.vin }
        return String(car.vin.prefix(11)) + "******"
    }
}

// MARK: - Making the PDF

@MainActor
enum ReportPDF {
    static let size = CGSize(width: 612, height: 792)

    static func make(car: Car, kind: ReportKind, options: ExportOptions) -> URL? {
        let facts = ReportFacts(car: car, options: options)
        var pages: [AnyView] = []
        // The service history pages (also put after the resale report, so the
        // buyer can see the documented services it mentions).
        func servicePages() {
            // First page holds the summary and about five jobs; later pages ten.
            let jobs = Array(facts.services.reversed())  // newest first
            var chunks: [[ServiceEntry]] = []
            var rest = jobs[...]
            chunks.append(Array(rest.prefix(5))); rest = rest.dropFirst(5)
            while !rest.isEmpty { chunks.append(Array(rest.prefix(10))); rest = rest.dropFirst(10) }
            var number = 0
            for (i, chunk) in chunks.enumerated() {
                pages.append(AnyView(ServiceReportPage(facts: facts, jobs: chunk, startNumber: number + 1, first: i == 0, last: i == chunks.count - 1,
                                                       page: i + 1, pages: chunks.count)))
                number += chunk.count
            }
        }
        switch kind {
        case .service:
            servicePages()
        case .resale:
            pages.append(AnyView(ResaleReportPage(facts: facts)))
            if !facts.services.isEmpty { servicePages() }
        }
        if options.receipts {
            for entry in facts.services.reversed() {
                if let data = entry.receipt, let image = UIImage(data: data) {
                    pages.append(AnyView(ReceiptPage(entry: entry, image: image, facts: facts)))
                }
            }
        }

        let name = kind == .service ? "service history" : "resale report"
        let safe = facts.shortTitle.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe) \(name).pdf")
        var box = CGRect(origin: .zero, size: size)
        let info = [kCGPDFContextTitle as String: "\(facts.shortTitle) \(name)", kCGPDFContextCreator as String: "GarageTracker"] as CFDictionary
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, info) else { return nil }
        for page in pages {
            let renderer = ImageRenderer(content: page.frame(width: size.width, height: size.height).environment(\.colorScheme, .light))
            renderer.proposedSize = ProposedViewSize(size)
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }
}

// MARK: - Shared pieces

private let ink = Color(red: 0.07, green: 0.11, blue: 0.19)
private let soft = Color(red: 0.42, green: 0.46, blue: 0.53)
private let rule = Color(red: 0.86, green: 0.88, blue: 0.91)
private let panel = Color(red: 0.96, green: 0.97, blue: 0.98)
private let navy = Color(red: 0.11, green: 0.18, blue: 0.33)

private struct ReportHeader: View {
    let symbol: String
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold, design: .rounded))
            Text("GARAGETRACKER  •  \(title)").font(.system(size: 10.5, weight: .bold, design: .rounded)).tracking(0.4)
            Spacer()
        }
        .foregroundStyle(navy)
        .padding(.horizontal, 36).frame(height: 40)
        .background(panel)
        .overlay(alignment: .bottom) { rule.frame(height: 1) }
    }
}

private struct Fact: View {
    let label: String
    let value: String
    var note: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 8.5, design: .rounded)).foregroundStyle(soft)
            Text(value).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
            if let note { Text(note).font(.system(size: 7.5, design: .rounded)).foregroundStyle(soft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Box<Content: View>: View {
    var fill: Color = .white
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(rule, lineWidth: 0.8))
    }
}

private func heading(_ text: String) -> some View {
    Text(text.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(ink).tracking(0.3)
}

// MARK: - Service history page

private struct ServiceReportPage: View {
    let facts: ReportFacts
    let jobs: [ServiceEntry]
    let startNumber: Int
    let first: Bool
    let last: Bool
    let page: Int
    let pages: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ReportHeader(symbol: "car.side.fill", title: "SERVICE HISTORY REPORT")
            VStack(alignment: .leading, spacing: 14) {
                if first {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(facts.shortTitle).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(ink)
                        Text(subline).font(.system(size: 8.5, design: .rounded)).foregroundStyle(soft)
                    }
                    Box(fill: panel) {
                        HStack(alignment: .top, spacing: 10) {
                            Fact(label: "Current odometer", value: facts.odometer ?? "Not recorded")
                            Fact(label: "Total services", value: "\(facts.services.count) \(facts.services.count == 1 ? "job" : "jobs")")
                            Fact(label: "Oil", value: facts.oilSpec ?? "Not recorded")
                            Fact(label: "Average interval", value: facts.averageInterval ?? "Not enough data")
                        }
                    }
                    if hasSpecs {
                        heading("Vehicle specifications and fluids")
                        Box {
                            HStack(alignment: .top, spacing: 10) {
                                if !facts.car.engine.isEmpty { Fact(label: "Engine", value: facts.car.engine) }
                                if let tires = facts.tires { Fact(label: "Tire size", value: tires) }
                                if !facts.car.oilFilter.isEmpty { Fact(label: "Oil filter", value: facts.car.oilFilter) }
                                if !facts.car.airFilter.isEmpty { Fact(label: "Air filter", value: facts.car.airFilter) }
                                if !facts.car.cabinFilter.isEmpty { Fact(label: "Cabin filter", value: facts.car.cabinFilter) }
                            }
                        }
                    }
                    heading("Detailed service log")
                } else {
                    Text("\(facts.shortTitle): service log, continued").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(ink)
                }
                if jobs.isEmpty {
                    Box { Text("No services logged yet.").font(.system(size: 10, design: .rounded)).foregroundStyle(soft) }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(jobs.enumerated()), id: \.element.id) { index, job in
                            row(job, number: startNumber + index)
                            if index < jobs.count - 1 { rule.frame(height: 0.8) }
                        }
                    }
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(rule, lineWidth: 0.8))
                }
                if last && facts.options.prices { totals }
                Spacer(minLength: 0)
                HStack {
                    Text("Owner-kept records from GarageTracker. Not a mechanical inspection or dealer record.")
                    Spacer()
                    Text("Page \(page) of \(pages)")
                }
                .font(.system(size: 7, design: .rounded)).foregroundStyle(soft)
            }
            .padding(.horizontal, 36).padding(.top, 20).padding(.bottom, 22)
        }
        .background(Color.white)
    }

    private var subline: String {
        var parts: [String] = []
        if !facts.car.plate.isEmpty { parts.append("Plate: \(facts.car.plate)") }
        if let ends = facts.registrationEnds { parts.append("Registration valid until \(ends.formatted(date: .abbreviated, time: .omitted))") }
        parts.append("Made \(facts.now.formatted(date: .abbreviated, time: .omitted))")
        return parts.joined(separator: "  •  ")
    }

    private var hasSpecs: Bool {
        !facts.car.engine.isEmpty || facts.tires != nil || !facts.car.oilFilter.isEmpty || !facts.car.airFilter.isEmpty || !facts.car.cabinFilter.isEmpty
    }

    private func row(_ job: ServiceEntry, number: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .frame(width: 18, height: 18).background(navy, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text([job.date.formatted(date: .abbreviated, time: .omitted), job.odometerKm.map(facts.distance), job.kind]
                    .compactMap { $0 }.joined(separator: "  •  "))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(ink)
                HStack(alignment: .top, spacing: 14) {
                    if facts.options.shop {
                        Fact(label: job.diy ? "Done by" : "Shop", value: facts.shop(job)).frame(width: 120, alignment: .leading)
                    }
                    if let detail = facts.detail(job) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(detail.label).font(.system(size: 8.5, design: .rounded)).foregroundStyle(soft)
                            Text(detail.text).font(.system(size: 9, design: .rounded)).foregroundStyle(ink).lineLimit(2)
                        }
                    }
                }
            }
            Spacer(minLength: 6)
            if facts.options.prices, let total = job.total {
                Text(Units.money(total)).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(ink)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var totals: some View {
        Box(fill: panel) {
            HStack(spacing: 12) {
                Text("Total service spend: \(Units.money(facts.totalSpend))").fontWeight(.semibold)
                if facts.partsSpend > 0 { Text("Parts: \(Units.money(facts.partsSpend))") }
                if facts.laborSpend > 0 { Text("Labor: \(Units.money(facts.laborSpend))") }
                if let next = facts.nextOilDue { Text("Next due: \(next)") }
            }
            .font(.system(size: 8.5, design: .rounded)).foregroundStyle(ink)
        }
    }
}

// MARK: - Resale page

private struct ResaleReportPage: View {
    let facts: ReportFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ReportHeader(symbol: "shield.lefthalf.filled", title: "VEHICLE RESALE REPORT")
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    if let data = facts.car.photo, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(maxWidth: .infinity).frame(height: 210).clipped()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(facts.fullTitle).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(ink)
                        HStack(alignment: .top, spacing: 10) {
                            if !facts.car.engine.isEmpty { Fact(label: "Engine", value: facts.car.engine) }
                            if let odo = facts.odometer {
                                Fact(label: "Current odometer", value: odo,
                                     note: facts.perYear.map { "About \(Units.number($0)) \(Units.distanceUnit) a year" })
                            }
                            if !colors.isEmpty { Fact(label: "Color", value: colors) }
                            if let vin = facts.maskedVIN { Fact(label: "VIN", value: vin) }
                        }
                    }
                    .padding(14)
                }
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(rule, lineWidth: 0.8))

                HStack(alignment: .top, spacing: 10) {
                    Box(fill: panel) {
                        VStack(alignment: .leading, spacing: 10) {
                            if let mileage = mileageLine {
                                highlight("gauge.with.dots.needle.33percent", mileage.0, mileage.1)
                            }
                            highlight("drop.fill", "Regular oil changes", oilLine)
                        }
                    }
                    Box(fill: panel) {
                        VStack(alignment: .leading, spacing: 10) {
                            highlight("wrench.and.screwdriver.fill", "\(facts.services.count) documented \(facts.services.count == 1 ? "service" : "services")",
                                      "Kept in the owner's digital service log")
                            highlight("star.fill", "Upgrades", upgradeLine)
                        }
                    }
                }

                if !facts.mods.isEmpty {
                    Box(fill: panel) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Upgrades and accessories").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(ink)
                            ForEach(facts.mods.reversed().prefix(5), id: \.id) { mod in
                                Text("•  \(mod.kind) (\(mod.date.formatted(.dateTime.month(.abbreviated).year())))")
                                    .font(.system(size: 9.5, design: .rounded)).foregroundStyle(ink)
                            }
                        }
                    }
                }

                if let owning = facts.ownership {
                    Box(fill: panel) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Cost of owning").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(ink)
                            ForEach(owning, id: \.0) { label, value in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(label).font(.system(size: 9.5, design: .rounded)).foregroundStyle(soft)
                                    Spacer()
                                    Text(value).font(.system(size: 9.5, weight: label.contains("cost") || label.contains("Cost") ? .bold : .regular)).foregroundStyle(ink)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Maintenance history").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(ink)
                    let recent = Array(facts.services.reversed().prefix(facts.mods.isEmpty ? (facts.ownership == nil ? 9 : 5) : (facts.ownership == nil ? 6 : 3)))
                    if recent.isEmpty {
                        Text("No services logged yet.").font(.system(size: 9.5, design: .rounded)).foregroundStyle(soft)
                    }
                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, job in
                        HStack(spacing: 8) {
                            Circle().fill(navy).frame(width: 6, height: 6)
                            Text(line(job)).font(.system(size: 9.5, design: .rounded)).foregroundStyle(ink).lineLimit(1)
                        }
                        .overlay(alignment: .leading) {
                            if index < recent.count - 1 { navy.frame(width: 1, height: 14).offset(x: 2.5, y: 10) }
                        }
                    }
                    if facts.services.count > recent.count {
                        Text("and \(facts.services.count - recent.count) earlier").font(.system(size: 8.5, design: .rounded)).foregroundStyle(soft).padding(.leading, 14)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal").font(.system(size: 10, design: .rounded))
                    Text("Owner-kept maintenance log  •  Made with GarageTracker  •  \(facts.now.formatted(date: .abbreviated, time: .omitted))")
                    Spacer()
                }
                .font(.system(size: 7.5, design: .rounded)).foregroundStyle(soft)
                Text("From the owner's own records. Not a mechanical inspection, vehicle history report or dealer record.")
                    .font(.system(size: 7, design: .rounded)).foregroundStyle(soft)
            }
            .padding(.horizontal, 36).padding(.top, 16).padding(.bottom, 20)
        }
        .background(Color.white)
    }

    private var colors: String {
        [facts.car.exteriorColor, facts.car.interiorColor].filter { !$0.isEmpty }.joined(separator: " / ")
    }

    /// A buyer-friendly line about yearly mileage (compared with about 13,500
    /// miles a year, the U.S. average, only when it's lower).
    private var mileageLine: (String, String)? {
        guard let perYear = facts.perYear else { return nil }
        let miles = Units.miles ? perYear : perYear / Units.kmPerMile
        let value = "\(Units.number(perYear)) \(Units.distanceUnit) a year"
        if miles < 12_000 { return ("Low yearly mileage", "\(value), below the U.S. average") }
        return ("Yearly mileage", value)
    }

    private var oilLine: String {
        let count = facts.oilChanges.count
        guard count > 0 else { return "No oil changes logged yet" }
        var text = "\(count) logged"
        if let every = facts.oilInterval { text += ", about every \(facts.distance(every))" }
        if !facts.car.oilType.isEmpty { text += " with \(facts.car.oilType)" }
        return text
    }

    private var upgradeLine: String {
        let mods = facts.mods
        guard !mods.isEmpty else { return "None logged" }
        let total = mods.compactMap(\.total).reduce(0, +)
        let names = mods.reversed().prefix(2).map(\.kind).joined(separator: ", ")
        return total > 0 && facts.options.prices ? "\(names) (\(Units.money(total)) invested)" : names
    }

    private func highlight(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, design: .rounded)).foregroundStyle(navy).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased()).font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text(text).font(.system(size: 8.5, design: .rounded)).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ job: ServiceEntry) -> String {
        var parts = [job.date.formatted(date: .abbreviated, time: .omitted)]
        if let km = job.odometerKm { parts.append(facts.distance(km)) }
        var what = job.kind
        if facts.options.shop, !job.diy, !job.shop.isEmpty { what += " (\(job.shop))" }
        parts.append(what)
        return parts.joined(separator: "  •  ")
    }
}

// MARK: - Receipt page

private struct ReceiptPage: View {
    let entry: ServiceEntry
    let image: UIImage
    let facts: ReportFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Receipt: \(entry.kind), \(entry.date.formatted(date: .abbreviated, time: .omitted))")
                .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(ink)
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(36)
        .background(Color.white)
    }
}
