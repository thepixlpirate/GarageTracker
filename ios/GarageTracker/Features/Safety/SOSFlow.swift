import AudioToolbox
import CoreHaptics
import CoreLocation
import MessageUI
import SwiftUI

/// The SOS screen: tap (or press and hold) the big button, then a 10-second
/// countdown that buzzes every second and can be slid away. At zero your
/// family gets an alert with where you are, and the next screen offers to
/// call 911 and text your emergency contacts.
struct SOSFlowView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// Practice: the countdown and buzzing happen, but nothing is sent.
    var practice = false
    /// The group's name, for the header.
    var groupName: String? = nil
    /// Open straight to the "sent" screen (tapping your own SOS banner), for
    /// 911, texting your contacts, or saying you're safe.
    var startSent = false

    enum Stage { case ready, counting, sent }
    @State private var stage: Stage = .ready
    @State private var left = 10
    @State private var problem: String?
    @State private var texting = false
    @State private var textBody = ""
    @State private var showInfo = false
    @State private var pulse = false
    @State private var spotLine: String?
    @State private var haptics = SOSHaptics()
    @State private var pickingContact = false

    private var safety: SafetyCenter { app.safety }
    /// Light or dark, as the app is set (Settings › Appearance).
    static var phoneScheme: ColorScheme { AppLook.isDark ? .dark : .light }
    /// The countdown's soft pink-white page in light mode, and its dark ink.
    static let lightPage = Color(red: 1, green: 0.965, blue: 0.96)
    static let lightInk = Color(red: 0.17, green: 0.06, blue: 0.05)

    private var family: [Driver] { app.peopleOnMap.map(\.driver).filter { $0.userId != app.profile?.userId } }
    private var reach: Int { (app.hasFamily ? family.count : 0) + safety.contacts.count }

    var body: some View {
        VStack(spacing: 0) {
            if stage != .counting {
            HStack {
                if stage != .counting {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.rounded(16, .semibold)) }
                        .accessibilityLabel("Close")
                } else { Color.clear.frame(width: 24) }
                Spacer()
                Text("SOS").font(.rounded(16, .semibold))
                Spacer()
                Button { showInfo = true } label: { Image(systemName: "info.circle").font(.rounded(18)) }
                    .accessibilityLabel("How SOS works")
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 18)
            .padding(.top, 20)
            }

            switch stage {
            case .ready: readyView
            case .counting: countdownView
            case .sent: sentView
            }
        }
        .background((stage == .counting ? (Self.phoneScheme == .dark ? Color.black : Self.lightPage) : Color.hubBackground).ignoresSafeArea())
        // Dark only while counting down. Going back sets the phone's own look
        // again (leaving it unset kept the page stuck in dark).
        .preferredColorScheme(Self.phoneScheme)
        .fontDesign(.rounded)
        .interactiveDismissDisabled(stage == .counting)
        .sheet(isPresented: $showInfo) { SOSIntroView() }
        .onDisappear { SOSFlashlight.shared.stop() }
        .sheet(isPresented: $texting) {
            MessageComposer(recipients: safety.contacts.map(\.phone), text: textBody).ignoresSafeArea()
        }
        .sheet(isPresented: $pickingContact) {
            ContactPicker { name, phone in
                safety.addContact(EmergencyContact(name: name, phone: phone))
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    if MFMessageComposeViewController.canSendText() { texting = true }
                }
            }
            .ignoresSafeArea()
        }
        .task {
            guard startSent, stage == .ready else { return }
            stage = .sent
            textBody = await safety.emergencyText(kind: safety.lastSent?.kind ?? "sos", at: await safety.currentLocation())
        }
        .task(id: stage) {
            guard stage == .counting else { return }
            left = 10
            haptics.prepare()
            Task { await findSpot() }
            while left > 0 && stage == .counting {
                // A buzz each second, like a heartbeat; the last 3 are strong.
                haptics.tick(strong: left <= 3)
                try? await Task.sleep(for: .seconds(1))
                if stage != .counting { return }
                left -= 1
            }
            if stage == .counting { await send() }
        }
    }

    // MARK: Ready

    private var readyView: some View {
        VStack(spacing: 0) {
            Spacer()
            Button {
                start()
            } label: {
                ZStack {
                    SOSPulseRings(size: 250)
                    Circle()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.32, blue: 0.3), Color(red: 0.8, green: 0.07, blue: 0.1)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 250, height: 250)
                        .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 6).padding(10))
                        .shadow(color: .red.opacity(0.5), radius: 24, y: 8)
                    VStack(spacing: 4) {
                        Text("SOS").font(.system(size: 64, weight: .heavy, design: .rounded))
                        Text("Tap to send").font(.rounded(18, .bold))
                        Text("(or press and hold)").font(.rounded(12)).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                }
                .frame(width: 330, height: 330)
            }
            .buttonStyle(PressableStyle())
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in start() })
            .accessibilityLabel("Send SOS")
            .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { pulse = true } }
            Spacer()
            VStack(spacing: 10) {
                if reach == 0 {
                    Text("Invite people to your group or add emergency contacts so your SOS reaches someone. You can always call 911.")
                        .font(.rounded(13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.horizontal, 25)
                } else {
                    recipientsCard(onDark: Self.phoneScheme == .dark,
                                   title: "Your location & live status will be sent to",
                                   footer: "Your SOS will go to \(reach) \(reach == 1 ? "person" : "people").")
                }
            }
            .padding(.bottom, 20)
            Button {
                if let url = URL(string: "tel://911") { openURL(url) }
            } label: {
                Label("Call 911 now", systemImage: "phone.fill")
                    .font(.rounded(15, .bold))
                    .foregroundStyle(Color.important)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Color.red.opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
    }

    private func start() {
        guard stage == .ready else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .counting }
    }

    // MARK: Countdown

    private var countdownView: some View {
        let dark = Self.phoneScheme == .dark
        let ink: Color = dark ? .white : Self.lightInk
        let bar: Color = dark ? Color(white: 0.07) : .white
        return VStack(spacing: 0) {
            HazardStripes(light: !dark).frame(height: 10)
            // Header
            ZStack {
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .ready }
                    } label: {
                        Image(systemName: "chevron.left").font(.rounded(20, .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Cancel SOS")
                    Spacer()
                    Button { showInfo = true } label: {
                        Image(systemName: "info.circle").font(.rounded(20)).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("How SOS works")
                }
                VStack(spacing: 3) {
                    HStack(spacing: 7) {
                        Image(systemName: "light.beacon.max.fill").foregroundStyle(Color.red)
                        Text("EMERGENCY SOS").font(.rounded(22, .heavy))
                            .foregroundStyle(dark ? Color.white : Color(red: 0.79, green: 0.19, blue: 0.16))
                            .shadow(color: .red.opacity(dark ? 0.8 : 0.15), radius: 8)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.green).font(.rounded(10))
                        Text("GPS Location Sharing Active • \(groupName ?? "Family") Alert")
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(.rounded(11)).foregroundStyle(ink.opacity(0.65))
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 8).padding(.vertical, 8)
            .background(bar)
            .overlay(alignment: .bottom) { Rectangle().fill(dark ? Color.white.opacity(0.08) : Color.red.opacity(0.15)).frame(height: 1) }

            VStack(spacing: 22) {
                    Text(practice ? "PRACTICE SOS IN" : "SENDING SOS IN")
                        .font(.rounded(24, .bold)).foregroundStyle(ink)
                    SOSDial(left: left, total: 10, light: !dark)
                        .frame(width: 270, height: 270)
                    recipients
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // Faint rings behind; in the background so they never widen the page.
                ZStack {
                    ForEach(0..<4) { i in
                        Circle().stroke(Color.red.opacity((dark ? 0.18 : 0.14) - Double(i) * 0.03), lineWidth: 1)
                            .frame(width: 300 + CGFloat(i) * 90, height: 300 + CGFloat(i) * 90)
                            .scaleEffect(pulse ? 1.03 : 0.98)
                    }
                }
                .allowsHitTesting(false)
            }
            .clipped()

            VStack(spacing: 14) {
                Button {
                    if let url = URL(string: "tel://911") { openURL(url) }
                } label: {
                    Label("CALL 911 NOW", systemImage: "phone.fill")
                        .font(.rounded(22, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(
                            LinearGradient(colors: [Color(red: 1, green: 0.32, blue: 0.3), Color(red: 0.85, green: 0.1, blue: 0.1)], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                        .overlay(Capsule().stroke(Color(red: 1, green: 0.55, blue: 0.5), lineWidth: 1.5))
                        .shadow(color: .red.opacity(dark ? 0.7 : 0.3), radius: dark ? 16 : 10)
                }
                SlideToCancel {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .ready }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "mappin").foregroundStyle(.red)
                    Text(spotLine ?? "Finding your location…").lineLimit(1).minimumScaleFactor(0.6)
                }
                .font(.rounded(12, .semibold)).foregroundStyle(ink)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(bar)
            .overlay(alignment: .top) { if !dark { Rectangle().fill(Color.red.opacity(0.15)).frame(height: 1) } }
            HazardStripes(light: !dark).frame(height: 10)
        }
        .background {
            RadialGradient(colors: dark ? [Color(red: 0.35, green: 0.03, blue: 0.03), .black]
                                        : [Color(red: 1, green: 0.88, blue: 0.87), Self.lightPage],
                           center: .center, startRadius: 20, endRadius: 420)
                .ignoresSafeArea()
        }
        .onAppear { withAnimation(.easeInOut(duration: 1).repeatForever()) { pulse.toggle() } }
    }

    private var recipients: some View {
        recipientsCard(onDark: Self.phoneScheme == .dark, title: "Your location & live status will be sent to\(app.hasFamily && !family.isEmpty ? " your group" : "").", footer: alertLine)
    }

    /// Who the SOS goes to, as name chips on a glass card. Used before
    /// sending (light or dark) and during the countdown (dark).
    private func recipientsCard(onDark: Bool, title: String, footer: String) -> some View {
        let people = app.hasFamily ? family : []
        let ink: Color = onDark ? .white : .primary
        let glass: Color = onDark ? .white : .primary
        return VStack(spacing: 10) {
            Text(title)
                .font(.rounded(15, .medium)).foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !people.isEmpty || !safety.contacts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(people, id: \.userId) { person in
                            HStack(spacing: 7) {
                                PersonAvatar(driver: person, size: 26, ringWidth: 0)
                                    .overlay(alignment: .bottomTrailing) {
                                        // Green when their phone checked in lately.
                                        if let seen = person.seenAt, Date().timeIntervalSince(seen) < 600 {
                                            Circle().fill(.green).frame(width: 9, height: 9)
                                                .overlay(Circle().stroke(onDark ? Color(red: 0.2, green: 0.05, blue: 0.05) : Color.white, lineWidth: 1.5))
                                        }
                                    }
                                Text(person.name).font(.rounded(14, .semibold)).foregroundStyle(ink).lineLimit(1)
                            }
                            .padding(.leading, 5).padding(.trailing, 12).padding(.vertical, 5)
                            .background(glass.opacity(0.07), in: Capsule())
                            .overlay(Capsule().stroke(glass.opacity(0.14), lineWidth: 1))
                        }
                        ForEach(safety.contacts) { contact in
                            HStack(spacing: 7) {
                                Image(systemName: "phone.fill").font(.rounded(11, .bold)).foregroundStyle(.white)
                                    .frame(width: 26, height: 26).background(Color.red.opacity(0.75), in: Circle())
                                Text(contact.name).font(.rounded(14, .semibold)).foregroundStyle(ink).lineLimit(1)
                            }
                            .padding(.leading, 5).padding(.trailing, 12).padding(.vertical, 5)
                            .background(glass.opacity(0.07), in: Capsule())
                            .overlay(Capsule().stroke(glass.opacity(0.14), lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .fixedSize(horizontal: people.count + safety.contacts.count <= 2, vertical: false)
            }
            Text(footer).font(.rounded(13)).foregroundStyle(ink.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(onDark ? AnyShapeStyle(Color.white.opacity(0.1)) : AnyShapeStyle(Color.white.opacity(0.9)),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(glass.opacity(0.14), lineWidth: 1))
        .padding(.horizontal, 22)
    }

    private var alertLine: String {
        let names = family.map(\.firstName)
        if app.hasFamily, !names.isEmpty {
            let shown: String
            switch names.count {
            case 1: shown = names[0]
            case 2: shown = "\(names[0]) & \(names[1])"
            default: shown = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " +\(names.count - 3)" : "")
            }
            return "\(shown) will be alerted right away\(safety.contacts.isEmpty ? "" : ", and a text to your emergency contacts will be ready")."
        }
        if !safety.contacts.isEmpty { return "Your emergency contacts' text will be ready to send." }
        return "Add people or emergency contacts so your SOS reaches someone."
    }

    private func findSpot() async {
        guard let spot = await safety.currentLocation() else { return }
        let c = spot.coordinate
        func dms(_ v: Double, _ pos: String, _ neg: String) -> String {
            let a = abs(v), d = Int(a), m = Int((a - Double(d)) * 60)
            return "\(d)° \(m)′ \(v >= 0 ? pos : neg)"
        }
        var city: String?
        if let place = try? await CLGeocoder().reverseGeocodeLocation(spot).first {
            city = [place.locality, place.administrativeArea].compactMap { $0 }.joined(separator: ", ")
        }
        let signal = spot.horizontalAccuracy < 0 ? "Weak" : spot.horizontalAccuracy <= 20 ? "Strong" : spot.horizontalAccuracy <= 100 ? "Good" : "Weak"
        spotLine = [city.flatMap { $0.isEmpty ? nil : "Current Location: \($0)" } ?? "Current Location",
                    "\(dms(c.latitude, "N", "S")), \(dms(c.longitude, "E", "W"))",
                    "Signal: \(signal)"].joined(separator: " • ")
    }

    private func send() async {
        if practice {
            problem = nil
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .sent }
            textBody = await safety.emergencyText(kind: "sos", at: await safety.currentLocation())
            return
        }
        let spot = await safety.currentLocation()
        // Family sees the address and battery, not just a map pin.
        let note = await safety.sosNote(at: spot)
        problem = await safety.sendSOS(location: spot, message: note)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { stage = .sent }
        // Have the text ready: one tap sends it.
        textBody = await safety.emergencyText(kind: "sos", at: spot)
        if !practice && !safety.contacts.isEmpty && MFMessageComposeViewController.canSendText() { texting = true }
    }

    // MARK: Sent

    private var sentView: some View {
        VStack(spacing: 12) {
            Image(systemName: problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.rounded(52))
                .foregroundStyle(problem == nil ? Color.brand : Color.important)
                .padding(.top, 30)
            Text(practice ? "Practice done: nothing was sent" : problem == nil ? "Your group has been alerted" : "Your alert didn't send")
                .font(.sentient(23, .bold)).multilineTextAlignment(.center)
            Text(practice ? "For real, your group would get an alert now, and your emergency contacts' text would be ready to send." : problem ?? "They can see where you are. Stay where you are if it's safe.")
                .font(.rounded(13)).foregroundStyle(problem == nil ? Color.secondary : Color.important)
                .multilineTextAlignment(.center).padding(.horizontal, 21)
            Spacer()
            VStack(spacing: 12) {
                Button {
                    if practice { problem = "Practice: this would call 911."; return }
                    if let url = URL(string: "tel://911") { openURL(url) }
                } label: {
                    Label("Call 911", systemImage: "phone.fill")
                        .font(.rounded(18, .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(Color.red, in: Capsule())
                }
                Button {
                    if safety.contacts.isEmpty { pickingContact = true } else { texting = true }
                } label: {
                    Label(safety.contacts.isEmpty ? "Pick someone to text" : "Text my emergency contacts", systemImage: "message.fill")
                        .font(.rounded(14, .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.brand, in: Capsule())
                }
                .disabled(!MFMessageComposeViewController.canSendText())
                if SOSFlashlight.shared.isAvailable {
                    Button { SOSFlashlight.shared.toggle() } label: {
                        Label(SOSFlashlight.shared.isOn ? "Stop flashing" : "Flash my light",
                              systemImage: SOSFlashlight.shared.isOn ? "flashlight.off.fill" : "flashlight.on.fill")
                            .font(.rounded(14, .bold))
                            .foregroundStyle(SOSFlashlight.shared.isOn ? Color.black : .white)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(SOSFlashlight.shared.isOn ? Color.yellow : Color.navy, in: Capsule())
                    }
                    if SOSFlashlight.shared.isOn {
                        Text("Flashing SOS. Keep this screen open: iPhone stops the light if you lock it or leave the app.")
                            .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                Button {
                    Task {
                        SOSFlashlight.shared.stop()
                        if !practice { await safety.imOK() }
                        dismiss()
                    }
                } label: {
                    Text("I'm safe: cancel my SOS")
                        .font(.rounded(14, .bold)).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.chip, in: Capsule())
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 20)
        }
    }
}

/// A slider you drag all the way to cancel, so a bump can't cancel by mistake.
struct SlideToCancel: View {
    let onCancel: () -> Void
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 60
            let track = geo.size.width - knob - 8
            ZStack(alignment: .leading) {
                Capsule().fill(.white)
                    .overlay(Capsule().stroke(Color.red.opacity(0.5), lineWidth: 1.5))
                Text("Slide to cancel SOS")
                    .font(.rounded(19, .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob)
                    .opacity(1 - Double(offset / track))
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.35, blue: 0.3), Color(red: 0.88, green: 0.12, blue: 0.12)], startPoint: .top, endPoint: .bottom))
                    .frame(width: knob, height: knob)
                    .overlay(Image(systemName: "chevron.right.2").font(.rounded(22, .bold)).foregroundStyle(.white))
                    .shadow(color: .red.opacity(0.6), radius: 8)
                    .padding(4)
                    .offset(x: offset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in offset = min(track, max(0, value.translation.width)) }
                            .onEnded { _ in
                                if offset > track * 0.85 {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    onCancel()
                                }
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { offset = 0 }
                            }
                    )
            }
        }
        .frame(height: 68)
        .accessibilityElement()
        .accessibilityLabel("Cancel SOS")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onCancel() }
    }
}

/// The countdown dial: a ring of square-ended sections, one per second,
/// that go dark as time runs out, with a fine tick ring and numbers around it.
struct SOSDial: View {
    let left: Int
    let total: Int
    /// Light mode: a white face, pale used-up sections and dark numbers.
    var light = false

    private let red = Color(red: 1, green: 0.27, blue: 0.25)

    var body: some View {
        let sections = max(total, 1)
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let dial = size * 0.80
            ZStack {
                // The face.
                Circle()
                    .fill(RadialGradient(colors: light ? [Color(red: 1, green: 0.95, blue: 0.94), .white]
                                                       : [Color(red: 0.42, green: 0.04, blue: 0.04), Color(red: 0.12, green: 0.01, blue: 0.01)],
                                         center: .center, startRadius: 10, endRadius: dial / 2))
                    .frame(width: dial, height: dial)
                // Outer ring with fine ticks.
                Circle().stroke(red.opacity(0.9), lineWidth: 2)
                    .frame(width: dial, height: dial)
                    .shadow(color: .red.opacity(light ? 0.25 : 1), radius: 10)
                ForEach(0..<60, id: \.self) { i in
                    Rectangle()
                        .fill(light ? Color(red: 0.79, green: 0.19, blue: 0.16).opacity(i % 6 == 0 ? 0.9 : 0.4)
                                    : Color.white.opacity(i % 6 == 0 ? 0.7 : 0.35))
                        .frame(width: i % 6 == 0 ? 2 : 1, height: i % 6 == 0 ? 9 : 5)
                        .offset(y: -dial / 2 + 8)
                        .rotationEffect(.degrees(Double(i) * 6))
                }
                // One section per second, square ends with a small gap.
                ForEach(0..<sections, id: \.self) { i in
                    let start = Double(i) / Double(sections)
                    let gap = 0.008
                    let on = i < left
                    let ring = dial - 44
                    Circle()
                        .trim(from: start + gap, to: start + 1 / Double(sections) - gap)
                        .stroke(on ? AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.45, blue: 0.42), red], startPoint: .top, endPoint: .bottom))
                                   : AnyShapeStyle(light ? Color(red: 0.97, green: 0.85, blue: 0.84) : Color.red.opacity(0.14)),
                                style: StrokeStyle(lineWidth: 22, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .frame(width: ring, height: ring)
                        .shadow(color: on ? .red.opacity(light ? 0.3 : 0.8) : .clear, radius: light ? 4 : 8)
                }
                .animation(.easeInOut(duration: 0.45), value: left)
                // Thin inner ring.
                Circle().stroke(red.opacity(0.55), lineWidth: 1.5)
                    .frame(width: dial - 78, height: dial - 78)
                // A dot at the top, and the numbers around the outside.
                Circle().fill(red).frame(width: 7, height: 7)
                    .shadow(color: .red, radius: 4)
                    .offset(y: -dial / 2 - 12)
                ForEach(1...sections, id: \.self) { n in
                    let angle = (Double(n) - 0.5) / Double(sections) * 2 * .pi
                    let r = dial / 2 + 18
                    Text("\(n)")
                        .font(.rounded(12, .medium))
                        .foregroundStyle((light ? Color(red: 0.54, green: 0.29, blue: 0.27) : .white).opacity(n <= left ? (light ? 1 : 0.6) : 0.3))
                        .offset(x: CGFloat(sin(angle)) * r, y: -CGFloat(cos(angle)) * r)
                }
                VStack(spacing: 0) {
                    Text("\(left)")
                        .font(.rounded(dial * 0.42, .heavy))
                        .foregroundStyle(light ? SOSFlowView.lightInk : .white)
                        .shadow(color: .red.opacity(light ? 0.15 : 0.9), radius: light ? 4 : 14)
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                        // Swap the number cleanly (the old one used to smear into the new one).
                        .contentTransition(.identity)
                        .id(left)
                        .transition(.asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity), removal: .identity))
                    Text(left == 1 ? "SECOND" : "SECONDS")
                        .font(.rounded(17, .bold))
                        .foregroundStyle(light ? Color(red: 0.85, green: 0.23, blue: 0.2) : Color(red: 1, green: 0.4, blue: 0.38))
                        .offset(y: -6)
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: left)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .scaleEffect(left <= 3 ? (left.isMultiple(of: 2) ? 1.03 : 0.98) : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: left)
    }
}

/// Red and black warning stripes.
struct HazardStripes: View {
    /// Red on white in light mode, red on black in dark.
    var light = false
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light ? .white : .black))
            let w: CGFloat = 14
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + w, y: size.height))
                p.addLine(to: CGPoint(x: x + w + size.height, y: 0))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                p.closeSubpath()
                ctx.fill(p, with: .color(Color(red: 0.75, green: 0.1, blue: 0.1)))
                x += w * 2
            }
        }
        .accessibilityHidden(true)
    }
}

/// The countdown's buzz: a firm tap each second, and a long, strong buzz for
/// the last three. Falls back to the plain vibrate when haptics aren't there.
final class SOSHaptics {
    private var engine: CHHapticEngine?

    func prepare() {
        guard engine == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = false
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    func tick(strong: Bool) {
        guard let engine else {
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            if strong { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) } }
            return
        }
        let events: [CHHapticEvent]
        if strong {
            events = [
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.8),
                ], relativeTime: 0, duration: 0.5),
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 1),
                ], relativeTime: 0.55),
            ]
        } else {
            events = [
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.6),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ], relativeTime: 0, duration: 0.18),
            ]
        }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
    }
}


/// Red rings that pulse out from an SOS button, so it reads as urgent.
struct SOSPulseRings: View {
    var size: CGFloat
    @State private var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(Color.red.opacity(0.55), lineWidth: 3)
                    .frame(width: size, height: size)
                    .scaleEffect(animate ? 1.32 : 1)
                    .opacity(animate ? 0 : 0.9)
                    .animation(reduceMotion ? nil : .easeOut(duration: 2.1).repeatForever(autoreverses: false).delay(Double(i) * 0.7),
                               value: animate)
            }
            Circle().fill(Color.red.opacity(0.1)).frame(width: size * 1.12, height: size * 1.12)
        }
        .allowsHitTesting(false)
        .onAppear { animate = true }
    }
}
