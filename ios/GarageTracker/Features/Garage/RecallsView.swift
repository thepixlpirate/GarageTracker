import MapKit
import SwiftData
import SwiftUI

/// A vehicle's safety recalls: a status card, urgent ones first, then the
/// rest, and the ones you've had fixed.
struct RecallsView: View {
    let car: Car
    @State private var recalls: [Recall] = []
    @State private var statuses: [String: RecallStatus] = [:]
    @State private var checking = false
    @State private var open: Recall?
    @State private var showInfo = false

    private func status(_ r: Recall) -> RecallStatus { statuses[r.campaign] ?? .open }
    private var openOnes: [Recall] { recalls.filter { status($0) == .open } }
    private var urgent: [Recall] { openOnes.filter(\.urgent) }
    private var general: [Recall] { openOnes.filter { !$0.urgent } }
    private var completed: [Recall] { recalls.filter { status($0) == .completed } }
    private var notMine: [Recall] { recalls.filter { status($0) == .notMine } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                statusCard
                if !urgent.isEmpty { section("Needs attention", urgent) }
                if !general.isEmpty { section(urgent.isEmpty ? "Open recalls" : "Other open recalls", general) }
                if !completed.isEmpty { section("Fixed", completed) }
                if !notMine.isEmpty { section("Not for my vehicle", notMine) }
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                    Text("From the US National Highway Traffic Safety Administration (NHTSA) recall list, by make, model and year. Dealers fix safety recalls free of charge, and can confirm by your VIN whether yours is affected.")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Safety Recalls").font(.rounded(17, .semibold))
                    Text([car.title, car.subtitle, car.plate.isEmpty ? nil : car.plate.uppercased()].compactMap { $0 }.joined(separator: " • "))
                        .font(.rounded(12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showInfo = true } label: { Image(systemName: "info.circle") }
            }
        }
        .alert("About recalls", isPresented: $showInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Recalls come from the US government's free recall list for your vehicle's make, model and year, checked about once a week. Only those three things are sent. Mark a recall completed once the dealer fixes it, or not for my vehicle if the dealer says your VIN isn't included.")
        }
        .onAppear(perform: load)
        .task {
            if Recalls.lastChecked(car) == nil { await check() }
        }
        .sheet(item: $open, onDismiss: load) { recall in
            RecallDetailSheet(car: car, recall: recall)
        }
    }

    private func load() {
        recalls = Recalls.saved(for: car)
        statuses = Recalls.statuses(for: car)
    }

    private func check() async {
        checking = true
        await Recalls.check(car, notify: false)
        load()
        checking = false
    }

    // MARK: - Status card

    private var statusCard: some View {
        let count = openOnes.count
        let warm = count > 0
        let maker = car.make.isEmpty ? "the" : car.make.capitalized
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(warm ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
                    if warm {
                        Text("\(count)").font(.rounded(26, .bold)).foregroundStyle(.red)
                    } else {
                        Image(systemName: "checkmark.shield.fill").font(.rounded(26, .bold)).foregroundStyle(.green)
                    }
                }
                .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(recallHeadline).font(.rounded(20, .bold))
                    Text(warm ? "Repairs are free at any \(maker) dealer." : "Nothing needs fixing right now.")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Button { Task { await check() } } label: {
                HStack(spacing: 10) {
                    if checking { ProgressView() } else { Image(systemName: "arrow.clockwise").font(.rounded(15, .bold)) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(car.vin.isEmpty ? "Check again" : "Check my VIN again").font(.rounded(15, .semibold))
                        Text(Recalls.lastChecked(car).map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                            .font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(checking || car.year == nil || car.make.isEmpty)
            if car.year == nil || car.make.isEmpty || car.model.isEmpty {
                Text("Add the year, make and model on the edit page to check for recalls.").font(.rounded(12)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(warm ? Color.red.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1.5))
    }

    private var recallHeadline: String {
        let count = openOnes.count
        if Recalls.lastChecked(car) == nil { return "Not checked yet" }
        if count == 0 { return recalls.isEmpty ? "No recalls found" : "All recalls taken care of" }
        return count == 1 ? "1 open recall" : "\(count) open recalls"
    }

    // MARK: - Lists

    private func section(_ title: String, _ list: [Recall]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(title) · \(list.count)").font(.rounded(17, .bold)).padding(.top, 6)
            ForEach(list) { recall in
                Button { open = recall } label: { row(recall) }.buttonStyle(.plain)
            }
        }
    }

    private func row(_ recall: Recall) -> some View {
        let state = status(recall)
        let tint: Color = state != .open ? .secondary : recall.urgent ? .red : .orange
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: recall.symbol)
                .font(.rounded(18, .semibold))
                .foregroundStyle(state == .open ? tint : .secondary)
                .frame(width: 42, height: 42)
                .background((state == .open ? tint : Color.primary).opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(recall.part).font(.rounded(17, .bold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                if let area = recall.area {
                    Text(area).font(.rounded(12, .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(recall.consequence?.isEmpty == false ? recall.consequence! : recall.summary)
                    .font(.rounded(14)).foregroundStyle(.primary.opacity(0.75)).lineLimit(3).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    switch state {
                    case .completed: RecallTag(text: "Fixed", symbol: "checkmark.circle.fill", color: .green)
                    case .notMine: RecallTag(text: "Not for my VIN", symbol: "minus.circle.fill", color: .secondary)
                    case .open:
                        if recall.urgent {
                            RecallTag(text: recall.parkIt == true || recall.parkOutside == true ? "Urgent: call the dealer" : "Call the dealer",
                                      symbol: "exclamationmark.triangle.fill", color: .red)
                        } else {
                            RecallTag(text: "Open", symbol: "circle.fill", color: .orange)
                        }
                    }
                    Spacer(minLength: 4)
                    if let issued = recall.issued {
                        Text(issued.formatted(.dateTime.year())).font(.rounded(12)).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            }
            Image(systemName: "chevron.right").font(.rounded(13, .bold)).foregroundStyle(.tertiary).padding(.top, 12)
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .opacity(state == .open ? 1 : 0.7)
    }
}

struct RecallTag: View {
    let text: String
    var symbol: String? = nil
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: symbol == "circle.fill" ? 7 : 11, design: .rounded)) }
            Text(text)
        }
        .font(.rounded(12, .medium))
        .foregroundStyle(color == .secondary ? Color.secondary : color)
        .padding(.horizontal, 7).frame(height: 22)
        .background((color == .secondary ? Color.primary : color).opacity(color == .secondary ? 0.07 : 0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .lineLimit(1)
    }
}

/// One recall: the risk, the fix, the details, and what you did about it.
struct RecallDetailSheet: View {
    let car: Car
    let recall: Recall
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var context
    @State private var completing = false
    @State private var doneDate = Date()
    @State private var doneNote = ""
    @State private var logIt = true

    private var status: RecallStatus { Recalls.statuses(for: car)[recall.campaign] ?? .open }
    private var maker: String { (recall.manufacturer?.isEmpty == false ? recall.manufacturer! : car.make).capitalized }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        if recall.urgent { RecallTag(text: "Action Needed", symbol: "exclamationmark.triangle.fill", color: .red) }
                        RecallTag(text: "NHTSA \(recall.campaign)", color: .secondary)
                        Spacer()
                        if let issued = recall.issued {
                            Text("Issued \(issued.formatted(.dateTime.month(.abbreviated).year()))").font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    }
                    Text(recall.part).font(.rounded(26, .bold))
                    Text([car.make.capitalized, car.year.map(String.init).map { "\($0) \(car.model)" }, recall.area]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " • "))
                        .font(.rounded(14)).foregroundStyle(.secondary)
                    Text("Verified Recall • Free Dealer Fix").font(.rounded(12)).foregroundStyle(.secondary)

                    card {
                        Label("Safety Risk", systemImage: "exclamationmark.triangle.fill")
                            .font(.rounded(17, .semibold)).foregroundStyle(Color.orange)
                        Text(recall.summary).font(.rounded(15))
                        if let consequence = recall.consequence, !consequence.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(Color.red).frame(width: 8, height: 8).padding(.top, 6)
                                Text(consequence).font(.rounded(14, .medium)).foregroundStyle(Color(red: 0.6, green: 0.35, blue: 0.05))
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        if recall.parkOutside == true {
                            Label("Park outside and away from buildings until it's fixed.", systemImage: "house.slash.fill")
                                .font(.rounded(14, .semibold)).foregroundStyle(.red)
                        }
                        if recall.parkIt == true {
                            Label("Don't drive it until it's fixed.", systemImage: "hand.raised.fill")
                                .font(.rounded(14, .semibold)).foregroundStyle(.red)
                        }
                    }

                    if !recall.remedy.isEmpty {
                        card {
                            Label("Dealer Remedy", systemImage: "wrench.adjustable")
                                .font(.rounded(17, .semibold))
                            Text(recall.remedy).font(.rounded(15))
                            if let phone = recall.phone {
                                HStack {
                                    (Text("Customer service: ") + Text(phone).bold()).font(.rounded(14))
                                    Spacer()
                                    Button {
                                        if let url = URL(string: "tel://\(phone.filter(\.isNumber))") { openURL(url) }
                                    } label: {
                                        Label("Call \(maker)", systemImage: "phone.fill")
                                            .font(.rounded(14, .semibold))
                                            .padding(.horizontal, 12).frame(height: 34)
                                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    card {
                        Label("Details", systemImage: "list.clipboard")
                            .font(.rounded(17, .semibold))
                        HStack(alignment: .top) {
                            spec("VEHICLE", [car.year.map(String.init), car.make, car.model].compactMap { $0 }.joined(separator: " "))
                            spec("REPORTED", recall.issued?.formatted(date: .abbreviated, time: .omitted) ?? "-")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("STATUS").font(.rounded(11, .medium)).foregroundStyle(.secondary)
                                HStack(spacing: 5) {
                                    Circle().fill(status == .completed ? Color.green : status == .notMine ? Color.gray : Color.red).frame(width: 8, height: 8)
                                    Text(status == .completed ? "Completed" : status == .notMine ? "Not my VIN" : "Open").font(.rounded(14))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let notes = recall.notes, !notes.isEmpty {
                            Text(notes).font(.rounded(12)).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .background(Color.hubBackground)
            .safeAreaInset(edge: .bottom) { actions }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $completing) { completeSheet }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if status == .open {
                Button { completing = true } label: {
                    Label("Mark as Completed", systemImage: "checkmark.circle")
                        .font(.rounded(17, .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Text("Record the repair date or dealer confirmation").font(.rounded(12)).foregroundStyle(.secondary)
                Button { findDealer() } label: {
                    Label("Find a \(maker) Dealer", systemImage: "mappin.and.ellipse")
                        .font(.rounded(16, .semibold)).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.2), lineWidth: 1.5))
                }
                Button("Not Applicable to My VIN") {
                    Recalls.setStatus(.notMine, for: recall, car: car)
                    dismiss()
                }
                .font(.rounded(15)).foregroundStyle(.secondary)
            } else {
                Button("Mark as Open Again") {
                    Recalls.setStatus(.open, for: recall, car: car)
                    dismiss()
                }
                .font(.rounded(16, .semibold))
                .frame(maxWidth: .infinity).frame(height: 46)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.2), lineWidth: 1.5))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
        .background(.bar)
    }

    private var completeSheet: some View {
        NavigationStack {
            Form {
                DatePicker("Repaired on", selection: $doneDate, in: ...Date(), displayedComponents: .date)
                TextField("Dealer or confirmation number (optional)", text: $doneNote)
                Toggle("Add it to the service history", isOn: $logIt)
            }
            .navigationTitle("Recall completed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { completing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Recalls.setStatus(.completed, for: recall, car: car)
                        if logIt {
                            let entry = ServiceEntry(date: doneDate, kind: "Recall: \(recall.title)", cost: 0, shop: doneNote.isEmpty ? "\(maker) dealer" : doneNote,
                                                     notes: "Safety recall \(recall.campaign), fixed free by the dealer.")
                            entry.code = "general_repair"
                            context.insert(entry)
                            entry.car = car
                            try? context.save()
                        }
                        completing = false
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func findDealer() {
        let item = "\(car.make) dealer".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "maps://?q=\(item)") { openURL(url) }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func spec(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.rounded(11, .medium)).foregroundStyle(.secondary)
            Text(value).font(.rounded(14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
