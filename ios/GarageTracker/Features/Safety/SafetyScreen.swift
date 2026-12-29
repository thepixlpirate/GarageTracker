import ContactsUI
import MapKit
import MessageUI
import SwiftUI
import UserNotifications

/// Settings > SOS and crash detection: try an SOS safely, crash detection and
/// emergency contacts. (The SOS button itself is on the map.)
struct SafetySettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @AppStorage("safety.crashDetection") private var crashDetection = true
    @State private var sentSheet = false
    @State private var sending = false
    @State private var note: String?
    @State private var pickingContact = false
    @State private var texting: String?
    @State private var sosOpen = false
    @State private var practiceOpen = false
    @State private var previewEvent: SafetyEvent?
    @State private var previewCountdown: Int?

    private var safety: SafetyCenter { app.safety }
    @AppStorage("sos.family.count") private var sosFamilyCount = 0
    private var sosFamilySummary: String {
        sosFamilyCount == 0 ? "Everyone" : sosFamilyCount == 1 ? "1 person" : "\(sosFamilyCount) people"
    }

    @State private var showInfo = false
    @State private var previewTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let mine = safety.lastSent, mine.resolvedAt == nil {
                    Button { Task { await safety.imOK() } } label: {
                        HStack {
                            Image(systemName: "checkmark.shield.fill")
                            Text("I'm OK: cancel my alert").font(.rounded(16, .semibold))
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                CardSection(symbol: "wand.and.stars", title: "Test it",
                            footer: "The preview opens after a short countdown, showing how the alert pops up on your group's phones. Lock your screen or switch apps to see the notification too.") {
                    Button { practiceOpen = true } label: {
                        CardRow(symbol: "waveform.path.ecg", title: "Practice an SOS", detail: "(nothing is sent)", chevron: true) {
                            Text("Start practice").font(.rounded(15, .medium)).foregroundStyle(Color.brandDeep)
                        }
                    }
                    .buttonStyle(.plain)
                    CardDivider()
                    Button { startPreview() } label: {
                        CardRow(symbol: "eye.fill", title: "See what your group would see", chevron: previewCountdown == nil) {
                            if let previewCountdown {
                                Text(previewCountdown > 0 ? "\(previewCountdown)" : "")
                                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Color.brandDeep)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(previewCountdown != nil)
                }

                CardSection(symbol: "speaker.wave.3.fill", title: "Hearing alerts",
                            footer: "SOS and crash alerts can play even when your phone is on silent or in a Focus. \"Flash my light\" on the SOS screen blinks your flashlight in the SOS pattern while the screen is open. iPhone's LED Flash for Alerts (in Accessibility) can also flash your light for alerts.") {
                    NavigationLink { NotificationSoundsView() } label: {
                        CardRow(symbol: "music.note", title: "Alert sounds", detail: "Pick sounds, bypass silent mode", chevron: true)
                    }
                    .buttonStyle(.plain)
                    CardDivider()
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        CardRow(symbol: "flashlight.on.fill", tint: .orange, title: "LED Flash for Alerts", detail: "Settings › Accessibility › Audio & Visual", chevron: true)
                    }
                    .buttonStyle(.plain)
                }

                CardSection(symbol: "steeringwheel", title: "While driving",
                            footer: "If your phone feels a hard impact while you're driving and the car stops, GarageTracker asks if you're OK. If you don't answer within a minute, your group gets your location. It can't detect every crash and doesn't call 911.") {
                    Toggle(isOn: $crashDetection) {
                        HStack(spacing: 12) {
                            CardIcon(symbol: "car.side.rear.and.collision.and.car.side.front", tint: .red)
                            Text("Crash detection").font(.rounded(16, .semibold))
                        }
                    }
                    .tint(.green)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    CardDivider()
                    Button { app.drive.testCrashAlert() } label: {
                        CardRow(symbol: "bell.badge.fill", tint: .orange, title: "Try the crash alert", chevron: true)
                    }
                    .buttonStyle(.plain)
                }

                CardSection(symbol: "person.2.fill", title: "Who gets my SOS",
                            footer: "Only the people you pick get your SOS and crash alerts. If you don't pick anyone, everyone you share your location with does.") {
                    NavigationLink { SosFamilyPicker() } label: {
                        CardRow(symbol: "person.2.fill", title: "People who get my SOS", chevron: true) {
                            Text(sosFamilySummary).font(.rounded(15)).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                CardSection(symbol: "phone.connection.fill", title: "Emergency contacts",
                            footer: "People you can text your location to from an SOS, even if they don't have GarageTracker.") {
                    ForEach(safety.contacts) { contact in
                        CardRow(symbol: "person.crop.circle.fill", title: contact.name, detail: contact.phone) {
                            Button(role: .destructive) { safety.removeContact(contact) } label: {
                                Image(systemName: "minus.circle.fill").font(.rounded(20)).foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(contact.name)")
                        }
                        CardDivider()
                    }
                    Button { pickingContact = true } label: {
                        CardRow(symbol: "person.crop.circle.badge.plus", tint: .red, title: "Add an emergency contact") {
                            CardPill(title: "Add")
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .cardPage()
        .navigationTitle("SOS and crash detection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showInfo = true } label: { Image(systemName: "questionmark.circle") }
                    .accessibilityLabel("How SOS works")
            }
        }
        .overlay { if let previewCountdown { PreviewCountdown(left: previewCountdown) { cancelPreview() } } }
        .animation(.snappy, value: previewCountdown)
        .sheet(isPresented: $showInfo) { SOSIntroView() }
        .sheet(isPresented: $sentSheet) { afterSOS }
        .fullScreenCover(isPresented: $sosOpen) { SOSFlowView().environment(app) }
        .fullScreenCover(isPresented: $practiceOpen) { SOSFlowView(practice: true).environment(app) }
        .fullScreenCover(item: $previewEvent) { event in SOSIncomingView(event: event, preview: true).environment(app) }
        .sheet(isPresented: $pickingContact) {
            ContactPicker { name, phone in safety.addContact(EmergencyContact(name: name, phone: phone)) }
                .ignoresSafeArea()
        }
        .sheet(item: textingBinding) { text in
            MessageComposer(recipients: safety.contacts.map(\.phone), text: text.value)
                .ignoresSafeArea()
        }
    }

    private struct TextItem: Identifiable {
        let value: String
        var id: String { value }
    }

    private var textingBinding: Binding<TextItem?> {
        Binding(get: { texting.map(TextItem.init) }, set: { texting = $0?.value })
    }

    /// Count down right away (so it's clear something is happening) while
    /// finding where you are, then show your group's SOS screen about you.
    /// A notification fires too, so leaving the app shows it like the real one.
    private func startPreview() {
        previewCountdown = 3
        previewTask = Task {
            async let spotTask = safety.currentLocation()
            let me = app.profile
            let name = me?.name ?? "You"
            Notifier.now(id: "sos-preview-\(Date().timeIntervalSince1970)", title: "SOS from \(name) (preview)",
                         body: "\(name) needs help now.", after: 3)
            for n in stride(from: 3, through: 1, by: -1) {
                previewCountdown = n
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            previewCountdown = 0  // "Opening…" while the location finishes
            let spot = await spotTask
            let note = await safety.sosNote(at: spot)
            if Task.isCancelled { return }
            previewCountdown = nil
            previewEvent = SafetyEvent(
                id: -1, userId: me?.userId ?? 0, name: name, avatarUrl: me?.avatarUrl, kind: "sos",
                latitude: spot?.coordinate.latitude, longitude: spot?.coordinate.longitude,
                message: note, createdAt: Date(), resolvedAt: nil
            )
        }
    }

    private func cancelPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewCountdown = nil
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix("sos-preview-") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    private func sendSOS() async {
        sending = true
        defer { sending = false }
        note = await safety.sendSOS()
        sentSheet = true
    }

    @ViewBuilder private var afterSOS: some View {
        NavigationStack {
            List {
                Section {
                    if app.hasFamily {
                        Label(note == nil ? "Your family has been alerted" : "Family alert not sent", systemImage: note == nil ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(note == nil ? Color.brand : Color.brandDeep)
                    }
                    if let note { Text(note).font(.footnote) }
                }
                Section {
                    Button {
                        if let url = URL(string: "tel://911") { openURL(url) }
                    } label: {
                        Label("Call 911", systemImage: "phone.fill").foregroundStyle(.red)
                    }
                    Button {
                        Task {
                            let spot = await safety.currentLocation()
                            texting = await safety.emergencyText(kind: "sos", at: spot)
                        }
                    } label: {
                        Label("Text my emergency contacts", systemImage: "message.fill")
                    }
                    .disabled(safety.contacts.isEmpty || !MFMessageComposeViewController.canSendText())
                }
                if safety.lastSent != nil {
                    Section {
                        Button("I'm OK: cancel the alert") {
                            Task {
                                await safety.imOK()
                                sentSheet = false
                            }
                        }
                    }
                }
            }
            .navigationTitle("SOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { sentSheet = false } }
        }
    }
}

/// The countdown card shown before the SOS preview opens.
private struct PreviewCountdown: View {
    let left: Int
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.red.opacity(0.2), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: CGFloat(left) / 3)
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                    if left > 0 {
                        Text("\(left)").font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                    } else {
                        ProgressView().controlSize(.large)
                    }
                }
                .frame(width: 110, height: 110)
                Text(left > 0 ? "Showing what your group would see" : "Opening the preview…")
                    .font(.rounded(17, .semibold))
                    .multilineTextAlignment(.center)
                Text("Nothing is sent to anyone.")
                    .font(.rounded(14))
                    .foregroundStyle(.secondary)
                Button("Cancel", action: cancel)
                    .font(.rounded(16, .semibold))
                    .foregroundStyle(Color.brandDeep)
                    .padding(.top, 4)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .transition(.opacity)
    }
}

/// Pick which family members get your SOS and crash alerts.
struct SosFamilyPicker: View {
    @Environment(AppModel.self) private var app
    @AppStorage("sos.family.count") private var sosFamilyCount = 0
    @State private var members: [FamilyMember] = []
    @State private var picked: Set<Int> = []
    @State private var loaded = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                ForEach(members.filter { !$0.isYou }) { member in
                    Button {
                        if picked.contains(member.userId) { picked.remove(member.userId) } else { picked.insert(member.userId) }
                        Task { await save() }
                    } label: {
                        HStack {
                            Text(member.name).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: picked.contains(member.userId) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(picked.contains(member.userId) ? Color.brand : Color.secondary)
                        }
                    }
                }
            } footer: {
                Text(picked.isEmpty
                     ? "Nobody picked, so everyone you share your location with gets your SOS and crash alerts."
                     : "Only the people checked get your SOS and crash alerts. Your phone contacts below still get a text.")
            }
            if let problem {
                Section { Text(problem).foregroundStyle(Color.red) }
            }
        }
        .navigationTitle("Who gets my SOS")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if !loaded { ProgressView() } }
        .task { await load() }
    }

    private func load() async {
        defer { loaded = true }
        members = (try? await app.members()) ?? []
        picked = Set(await app.alertPicks("safety"))
        sosFamilyCount = picked.count
    }

    private func save() async {
        sosFamilyCount = picked.count
        do {
            try await app.saveAlertPicks(Array(picked).sorted(), for: "safety")
            problem = nil
        } catch {
            problem = "Couldn't save that. Check your connection and try again."
        }
    }
}

struct SOSButton: View {
    let sending: Bool
    let action: () -> Void
    @State private var holding = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.red.gradient)
                .frame(width: 123, height: 123)
                .shadow(color: .red.opacity(0.4), radius: holding ? 24 : 8)
            Circle()
                .trim(from: 0, to: holding ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 113, height: 113)
                .animation(holding ? .linear(duration: 3) : .easeOut(duration: 0.2), value: holding)
            if sending {
                ProgressView().tint(.white).controlSize(.large)
            } else {
                VStack(spacing: 2) {
                    Text("SOS").font(.rounded(33, .bold))
                    Text("Tap").font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
            }
        }
        .padding(.vertical, 10)
        .onTapGesture { action() }
        .accessibilityElement()
        .accessibilityLabel("SOS")
        .accessibilityHint("Opens SOS, with a countdown you can cancel")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// The countdown after a possible crash.
struct CrashAlertView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let started = app.safety.crashAt ?? context.date
            let left = max(0, Int(SafetyCenter.crashWait - context.date.timeIntervalSince(started)))
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "car.side.rear.and.collision.and.car.side.front")
                    .font(.rounded(52))
                    .foregroundStyle(.white)
                Text("Were you in a crash?")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                Text("Your family will be alerted in \(left) seconds.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Button {
                    app.safety.cancelCrash()
                } label: {
                    Text("I'm OK")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.red)
                }
                Button {
                    Task { await app.safety.crashNeedHelp() }
                } label: {
                    Text("I need help")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.red.gradient)
        }
    }
}

/// Pick a person's phone number from Contacts.
struct ContactPicker: UIViewControllerRepresentable {
    let onPick: (String, String) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return picker
    }

    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    @MainActor
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String, String) -> Void
        init(onPick: @escaping (String, String) -> Void) { self.onPick = onPick }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            guard let number = property.value as? CNPhoneNumber else { return }
            let name = CNContactFormatter.string(from: property.contact, style: .fullName) ?? "Contact"
            onPick(name, number.stringValue)
        }
    }
}

/// The Messages composer, filled in.
struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let text: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let composer = MFMessageComposeViewController()
        composer.recipients = recipients
        composer.body = text
        composer.messageComposeDelegate = context.coordinator
        return composer
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    @MainActor
    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            dismiss()
        }
    }
}
