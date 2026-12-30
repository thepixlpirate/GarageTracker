import MapKit
import SwiftUI

// The map look chooser (with little live previews) and the SOS walkthrough
// with a practice button that sends nothing.

enum MapLook: String, CaseIterable, Identifiable {
    case standard, hybrid, satellite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Streets"
        case .hybrid: return "Hybrid"
        case .satellite: return "Satellite"
        }
    }

    func style(details: Bool) -> MapStyle {
        let points: PointOfInterestCategories = details ? .all : .excludingAll
        switch self {
        case .standard: return .standard(elevation: .realistic, pointsOfInterest: points, showsTraffic: false)
        case .hybrid: return .hybrid(elevation: .realistic, pointsOfInterest: points, showsTraffic: false)
        case .satellite: return .imagery(elevation: .realistic)
        }
    }
}

/// Light or dark map: following the phone, or always one.
enum MapAppearance: String, CaseIterable, Identifiable {
    case phone, light, dark
    var id: String { rawValue }
    static let key = "map.appearance"
    var title: String {
        switch self {
        case .phone: return "Match Phone"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var symbol: String {
        switch self {
        case .phone: return "iphone"
        case .light: return "sun.max"
        case .dark: return "moon.fill"
        }
    }
}

/// Makes a map light or dark as picked in Map settings. "Match Phone" uses
/// the iPhone's own setting, even when the app is set to light or dark.
struct MapAppearanceModifier: ViewModifier {
    @AppStorage(MapAppearance.key) private var raw = MapAppearance.phone.rawValue
    @State private var phoneDark = MapAppearanceModifier.isPhoneDark

    /// The iPhone's setting (the screen isn't affected by the app's own choice).
    static var isPhoneDark: Bool { UIScreen.main.traitCollection.userInterfaceStyle == .dark }

    func body(content: Content) -> some View {
        let scheme: ColorScheme
        switch MapAppearance(rawValue: raw) ?? .phone {
        case .phone: scheme = phoneDark ? .dark : .light
        case .light: scheme = .light
        case .dark: scheme = .dark
        }
        return content
            .environment(\.colorScheme, scheme)
            .onAppear { phoneDark = Self.isPhoneDark }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                phoneDark = Self.isPhoneDark
            }
            .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { _ in
                // Catches the phone switching light/dark (like at sunset) while open.
                let now = Self.isPhoneDark
                if now != phoneDark { phoneDark = now }
            }
    }
}

extension View {
    func mapAppearance() -> some View { modifier(MapAppearanceModifier()) }
}

/// Which map look, and what's drawn on it.
struct MapTypeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("map.look") private var look = MapLook.standard.rawValue
    @AppStorage("map.showPlaces") private var showPlaces = true
    @AppStorage("map.showVehicles") private var showVehicles = true
    @AppStorage("map.showItems") private var showItems = true
    @AppStorage("map.businesses") private var businesses = false
    @AppStorage(MapAppearance.key) private var appearance = MapAppearance.phone.rawValue
    let center: CLLocationCoordinate2D?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Map settings") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("MAP TYPE").font(.rounded(12, .bold)).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(MapLook.allCases) { option in
                            Button {
                                look = option.rawValue
                            } label: {
                                VStack(spacing: 8) {
                                    preview(option)
                                        .allowsHitTesting(false)
                                        .frame(height: 86)
                                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .stroke(look == option.rawValue ? Color.brand : .white, lineWidth: 3)
                                        )
                                        .overlay(alignment: .topTrailing) {
                                            if look == option.rawValue {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.rounded(20, .bold))
                                                    .foregroundStyle(.white, Color.brand)
                                                    .padding(6)
                                            }
                                        }
                                        .shadow(color: .black.opacity(look == option.rawValue ? 0.15 : 0.06), radius: 6, y: 2)
                                    Text(option.title)
                                        .font(.rounded(12, look == option.rawValue ? .bold : .medium))
                                        .foregroundStyle(look == option.rawValue ? Color.brand : .primary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(look == option.rawValue ? .isSelected : [])
                        }
                    }
                    Text("APPEARANCE").font(.rounded(12, .bold)).foregroundStyle(.secondary).padding(.top, 8)
                    HStack(spacing: 4) {
                        ForEach(MapAppearance.allCases) { option in
                            let on = appearance == option.rawValue
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) { appearance = option.rawValue }
                            } label: {
                                Label(option.title, systemImage: option.symbol)
                                    .font(.rounded(14, on ? .bold : .medium))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .foregroundStyle(on ? Color.brand : .primary)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(on ? Color.card : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .shadow(color: .black.opacity(on ? 0.1 : 0), radius: 3, y: 1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(4)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    Text("SHOW ON MAP").font(.rounded(12, .bold)).foregroundStyle(.secondary).padding(.top, 8)
                    VStack(spacing: 0) {
                        toggle("Places", "Saved places and their alert circles", "mappin", Color.brand, $showPlaces)
                        Divider().padding(.leading, 62)
                        toggle("Vehicles", "Where each vehicle is and how fast", "car.fill", Color.navy, $showVehicles)
                        Divider().padding(.leading, 62)
                        toggle("Pets and items", "Trackers and tags", "tag.fill", .orange, $showItems)
                        Divider().padding(.leading, 62)
                        toggle("Shops and restaurants", "Businesses and other spots", "fork.knife", .teal, $businesses)
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
    }

    private func preview(_ option: MapLook) -> some View {
        let spot = center ?? CLLocationCoordinate2D(latitude: 39.7684, longitude: -86.1581)
        return Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 1200, longitudinalMeters: 1200)), interactionModes: [])
            .mapStyle(option.style(details: false)).mapAppearance()
            .allowsHitTesting(false)
    }

    private func toggle(_ title: String, _ detail: String, _ symbol: String, _ tint: Color, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(15, .semibold))
                    Text(detail).font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
        }
        .tint(Color.brand)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - SOS walkthrough

struct SOSIntroView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var page = 0
    @State private var practicing = false
    @State private var practiceDone = false
    @AppStorage("sos.introSeen") private var introSeen = false

    private let pages: [(String, String, String)] = [
        ("exclamationmark.shield.fill", "For when you feel unsafe", "SOS is for emergencies, or any time you need your group to know right away that something's wrong."),
        ("hand.tap.fill", "Tap, then 10 seconds", "Tap the red SOS button. Your phone buzzes through a 10-second countdown; slide to cancel if it was a mistake."),
        ("bell.and.waves.left.and.right.fill", "Your group is told", "Everyone in your group gets an alert with where you are, and it stays on their map until you say you're safe. You can text your emergency contacts or call 911 from the same screen."),
        ("flashlight.on.fill", "Flash your light", "Tap \"Flash my light\" to blink your flashlight in the SOS pattern so people nearby can spot you. Keep the screen open: iPhone turns the light off when you lock it or leave the app."),
        ("speaker.wave.3.fill", "Heard even on silent", "In Settings › Notifications › Sounds, turn on \"Bypass Focus and silent mode\" so SOS and crash alerts from your group still make a sound. Tip: iPhone's LED Flash for Alerts (Settings › Accessibility › Audio & Visual) flashes your light for alerts too."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "SOS") {
                introSeen = true
                dismiss()
            }
            if practicing {
                practice
            } else {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        VStack(spacing: 16) {
                            Spacer()
                            ZStack {
                                SOSPulseRings(size: 120)
                                Circle()
                                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.32, blue: 0.3), Color(red: 0.8, green: 0.07, blue: 0.1)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .frame(width: 120, height: 120)
                                    .shadow(color: .red.opacity(0.45), radius: 16, y: 6)
                                Image(systemName: pages[i].0)
                                    .font(.rounded(48, .bold))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 180, height: 180)
                            Text(pages[i].1).font(.hubTitle).multilineTextAlignment(.center)
                            Text(pages[i].2)
                                .font(.rounded(14))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 23)
                            Spacer()
                        }
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                VStack(spacing: 10) {
                    Button(page < pages.count - 1 ? "Next" : "Try a practice SOS") {
                        withAnimation {
                            if page < pages.count - 1 { page += 1 } else { practicing = true }
                        }
                    }
                    .buttonStyle(.pill(.strong))
                    Button("Done") {
                        introSeen = true
                        dismiss()
                    }
                    .font(.rounded(13, .semibold))
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
    }

    private var practice: some View {
        VStack(spacing: 16) {
            Spacer()
            Text(practiceDone ? "That's it!" : "Practice")
                .font(.hubTitle)
            Text(practiceDone
                ? "In a real emergency your group would get an alert with your location now. Nothing was sent: this was only practice."
                : "Tap the button. This is only practice: nothing is sent.")
                .font(.rounded(14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 23)
            SOSButton(sending: false) {
                withAnimation { practiceDone = true }
            }
            .sensoryFeedback(.success, trigger: practiceDone)
            Spacer()
            Button("Finish") {
                introSeen = true
                dismiss()
            }
            .buttonStyle(.pill(.strong))
            .padding(16)
        }
    }
}
