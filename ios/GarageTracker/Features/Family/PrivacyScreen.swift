import SwiftUI

/// Pause sharing, share only your rough area, guest links, and who looked.
struct PrivacyScreen: View {
    @Environment(AppModel.self) private var app
    @State private var state: PrivacyState?
    @State private var links: [GuestLink] = []
    @State private var error: String?
    @State private var makingLink = false
    @State private var sendLink: URL?

    @State private var asking: String?
    @State private var showInfo = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let state {
                    pauseSection(state)
                    areaSection(state)
                    if state.guestLinks { linksSection }
                    if state.viewLog {
                        CardSection(title: "Activity", footer: "See who in your family checked where you are, and when.") {
                            NavigationLink { WhoLookedView() } label: {
                                CardRow(symbol: "eye.fill", tint: .teal, title: "Who looked at my location", chevron: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
                if let error {
                    Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .cardPage()
        .navigationTitle("Privacy and sharing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInfo = true } label: { Image(systemName: "questionmark.circle") }
                    .accessibilityLabel("About these settings")
            }
        }
        .alert("Your privacy", isPresented: $showInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Pause or blur your location any time. Nothing about where you go is ever sold or shared outside the people you pick.")
        }
        .confirmationDialog(asking == "pause" ? "Pause sharing" : "Share my area only",
                            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible, presenting: asking) { what in
            durationButtons { change(what, $0) }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $makingLink) {
            NewGuestLinkView { _, url in
                makingLink = false
                sendLink = url
                Task { await load() }
            }
        }
        .sheet(item: Binding(get: { sendLink.map(IdentifiedURL.init) }, set: { sendLink = $0?.url })) { item in
            GuestLinkReadyView(url: item.url)
        }
    }

    // MARK: - Sections

    /// A switch that asks how long when you turn it on.
    private func timedSwitch(_ what: String, on: Bool) -> Binding<Bool> {
        Binding(get: { on }, set: { value in
            if value { asking = what } else { change(what, 0) }
        })
    }

    private func switchRow(_ symbol: String, _ tint: Color, _ title: String, detail: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                CardIcon(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(16, .semibold))
                    if let detail { Text(detail).font(.rounded(13)).foregroundStyle(Color.brandDeep) }
                }
            }
        }
        .tint(.brand)
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    @ViewBuilder private func pauseSection(_ state: PrivacyState) -> some View {
        CardSection(symbol: "timer", title: "Pause",
                    footer: "While paused, your location isn't sent or kept. Your family sees \"Paused\" instead of a dot that never moves.") {
            if state.canPause || state.paused {
                switchRow("pause.circle", .brand, "Pause sharing",
                          detail: state.paused ? untilText("Paused", state.pausedUntil) : nil,
                          isOn: timedSwitch("pause", on: state.paused))
            } else {
                CardRow(symbol: "pause.circle", tint: .gray, title: "Pause sharing", detail: "Your family has turned pausing off.")
            }
        }
    }

    @ViewBuilder private func areaSection(_ state: PrivacyState) -> some View {
        CardSection(symbol: "map.fill", title: "Area only",
                    footer: "Your family sees roughly where you are (within about a mile), not your exact spot. Arrive and leave alerts are skipped meanwhile.") {
            if state.canShareArea || state.approximate {
                switchRow("circle.dashed", .purple, "Share my area only",
                          detail: state.approximate ? untilText("On", state.approxUntil) : nil,
                          isOn: timedSwitch("area", on: state.approximate))
            } else {
                CardRow(symbol: "circle.dashed", tint: .gray, title: "Share my area only", detail: "Your family has turned this off.")
            }
        }
    }

    private var linksSection: some View {
        CardSection(symbol: "link", title: "Guest links",
                    footer: "Let someone outside the family (like a friend picking you up) follow you on a map in their browser, with nothing to install. It stops by itself.") {
            ForEach(links) { link in
                CardRow(symbol: "link", title: link.label.isEmpty ? "Guest link" : link.label,
                        detail: "Ends \(link.expiresAt.formatted(date: .omitted, time: .shortened))") {
                    Button("Stop") {
                        Task {
                            do {
                                try await app.stopGuestLink(link)
                                await load()
                            } catch { self.error = errorText(error) }
                        }
                    }
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(.red)
                    .buttonStyle(.plain)
                }
                CardDivider()
            }
            Button { makingLink = true } label: {
                CardRow(symbol: "link.badge.plus", tint: .cyan, title: "Send a guest link") {
                    CardPill(title: "Create")
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func durationButtons(_ pick: @escaping (Int) -> Void) -> some View {
        Button("For 1 hour") { pick(60) }
        Button("For 3 hours") { pick(180) }
        Button("Until tomorrow morning") { pick(minutesUntilMorning()) }
        Button("Until I turn it back on") { pick(-1) }
    }

    // MARK: - Work

    private func untilText(_ what: String, _ until: Date?) -> String {
        guard let until else { return "\(what) until you turn it back on" }
        let sameDay = Calendar.current.isDate(until, inSameDayAs: Date())
        return "\(what) until \(until.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened))"
    }

    private func minutesUntilMorning() -> Int {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return max(1, Int(morning.timeIntervalSinceNow / 60))
    }

    private func change(_ what: String, _ minutes: Int) {
        Task {
            do {
                state = try await app.setPrivacy(what, minutes: minutes)
            } catch {
                self.error = errorText(error)
            }
        }
    }

    private func load() async {
        do {
            let current = try await app.privacyState()
            state = current
            links = current.guestLinks ? try await app.guestLinks() : []
            error = nil
        } catch {
            self.error = errorText(error)
        }
    }
}

private struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct NewGuestLinkView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let made: (GuestLink, URL) -> Void
    @State private var label = ""
    @State private var hours = 1.0
    @State private var working = false
    @State private var error: String?

    private let choices: [(String, Double)] = [
        ("15 minutes", 0.25), ("1 hour", 1), ("4 hours", 4), ("8 hours", 8), ("1 day", 24), ("3 days", 72),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("Who it's for", prompt: "Optional, like Mom or Pickup", text: $label)
                    Picker("Works for", selection: $hours) {
                        ForEach(choices, id: \.1) { name, value in
                            Text(name).tag(value)
                        }
                    }
                } footer: {
                    Text("Anyone with the link can see where you are until it ends. You can stop it sooner.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Guest link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make link") {
                        working = true
                        Task {
                            do {
                                let (link, url) = try await app.makeGuestLink(hours: hours, label: label.trimmingCharacters(in: .whitespaces))
                                made(link, url)
                            } catch {
                                self.error = errorText(error)
                            }
                            working = false
                        }
                    }
                    .disabled(working)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct GuestLinkReadyView: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Image(systemName: "link.circle.fill")
                    .font(.rounded(46))
                    .foregroundStyle(.tint)
                Text("Your guest link is ready")
                    .font(.rounded(20, .bold))
                Text(url.absoluteString)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .padding(.horizontal)
                ShareLink(item: url, message: Text("Here's where I am. The link stops working by itself.")) {
                    Label("Send it", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)
                Spacer()
            }
            .padding(.top, 30)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}

struct WhoLookedView: View {
    @Environment(AppModel.self) private var app
    @State private var viewers: [LocationViewer] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List {
            if let error {
                Text(error).foregroundStyle(.red)
            } else if loaded && viewers.isEmpty {
                Text("Nobody has looked at your location in the last week.")
                    .foregroundStyle(.secondary)
            }
            ForEach(viewers) { viewer in
                HStack(spacing: 12) {
                    PersonAvatar(driver: Driver(userId: viewer.userId, name: viewer.name, avatarUrl: viewer.avatarUrl, markerColor: nil, seenAt: nil), size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewer.name)
                        Text("Last looked \(Format.ago(viewer.lastAt))")
                            .font(.rounded(12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(viewer.times == 1 ? "Once" : "\(viewer.times) times")
                        .font(.rounded(12))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Who looked")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { viewers = try await app.whoLooked() } catch { self.error = errorText(error) }
            loaded = true
        }
    }
}
