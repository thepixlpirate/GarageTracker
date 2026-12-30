import CoreLocation
import MapKit
import SwiftUI

/// What family sees when someone sends an SOS (or may have crashed): the whole
/// screen, an alarm sound, where they are on a map with the address, their
/// note (battery, etc.), and big buttons: directions and call 911. Closing it
/// keeps the red banner on the map until they're safe.
struct SOSIncomingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let event: SafetyEvent
    /// A practice look at this screen: nothing is sent.
    var preview = false
    @State private var address: String?
    @State private var problem: String?
    @State private var copied = false

    /// "39.76840, -86.15808": five decimals is about a meter, and how 911 reads it.
    static func coordinates(_ spot: CLLocationCoordinate2D) -> String {
        String(format: "%.5f, %.5f", spot.latitude, spot.longitude)
    }

    private var first: String { event.name.split(separator: " ").first.map(String.init) ?? event.name }
    private var isCrash: Bool { event.kind == "crash" }
    private var spot: CLLocationCoordinate2D? {
        guard let lat = event.latitude, let lon = event.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var who: Driver {
        Driver(userId: event.userId, name: event.name, avatarUrl: event.avatarUrl, markerColor: nil, seenAt: nil)
    }
    /// The short place name shown on the map ("New Castle, IN").
    private var town: String? {
        guard let address else { return nil }
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count >= 2 ? parts.suffix(2).joined(separator: ", ") : address
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header

                VStack(spacing: 12) {
                    if let spot { mapCard(spot) }
                    infoCard
                    if let spot {
                        DirectionsButton(spot: spot, name: event.name) {
                            bigButton("Get directions", "arrow.triangle.turn.up.right.diamond.fill",
                                      fill: LinearGradient(colors: [Color(red: 0.25, green: 0.47, blue: 1), Color(red: 0.13, green: 0.33, blue: 0.9)], startPoint: .top, endPoint: .bottom),
                                      glow: Color.blue)
                        }
                    }
                    Button {
                        if preview { problem = "Preview: this would call 911."; return }
                        if let url = URL(string: "tel://911") { openURL(url) }
                    } label: {
                        bigButton("Call 911", "phone.fill",
                                  fill: LinearGradient(colors: [Color(red: 0.95, green: 0.25, blue: 0.22), Color(red: 0.8, green: 0.1, blue: 0.1)], startPoint: .top, endPoint: .bottom),
                                  glow: Color.red)
                    }
                    Text("Can't reach \(first)? Call 911 and give them the address and exact location above.")
                        .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let problem {
                        Text(problem).font(.rounded(12, .semibold)).foregroundStyle(Color.important)
                    }
                    Button {
                        if preview { dismiss() } else { app.safety.closeIncoming() }
                    } label: {
                        Text("Close").font(.rounded(16, .bold)).foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Color.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                    }
                    Label("The red alert stays on the map until \(first) says they're safe.", systemImage: "shield.lefthalf.filled")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.hubBackground)
        .fontDesign(.rounded)
        .interactiveDismissDisabled()
        .task {
            if preview {
                // A short buzz, like the real alarm would start.
                PhoneRinger.shared.start(seconds: 3)
            }
            guard let lat = event.latitude, let lon = event.longitude else { return }
            address = await SafetyCenter.addressLine(for: CLLocation(latitude: lat, longitude: lon))
        }
    }

    /// Red top: their photo with rings pulsing out, who and what happened.
    private var header: some View {
        VStack(spacing: 10) {
            if preview {
                Label("PREVIEW · THIS IS WHAT YOUR FAMILY WOULD SEE", systemImage: "eye.fill")
                    .font(.rounded(10, .bold)).tracking(0.4)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.white.opacity(0.18), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            }
            ZStack {
                PulseRings(color: .white, size: 112, rings: 3)
                PersonAvatar(driver: who, size: 104, ring: .white)
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                if isCrash {
                    Image(systemName: "car.side.rear.and.collision.and.car.side.front")
                        .font(.rounded(15, .bold)).foregroundStyle(.white)
                        .padding(8).background(Color(red: 0.75, green: 0.08, blue: 0.08), in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                        .offset(x: 40, y: 38)
                }
            }
            .frame(height: 170)
            Text(isCrash ? "\(first) may have been in a crash" : "\(first) needs help")
                .font(.sentient(isCrash ? 26 : 30, .bold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Label("\(isCrash ? "Possible crash" : "SOS") sent \(Format.ago(event.createdAt))",
                      systemImage: isCrash ? "exclamationmark.triangle.fill" : "light.beacon.max.fill")
                    .font(.rounded(14, .semibold)).opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .padding(.bottom, 26)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.86, green: 0.12, blue: 0.12), Color(red: 0.55, green: 0.04, blue: 0.06)],
                               startPoint: .top, endPoint: .bottom)
                // Faint rings behind everything, like a radar.
                ForEach(1..<6) { n in
                    Circle().stroke(.white.opacity(0.07), lineWidth: 1.5)
                        .frame(width: CGFloat(n) * 110, height: CGFloat(n) * 110)
                        .offset(y: 10)
                }
            }
            .clipped()
        }
    }

    /// Where they are, with a red ring pulsing on them.
    private func mapCard(_ spot: CLLocationCoordinate2D) -> some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 900, longitudinalMeters: 900))) {
            Annotation(first, coordinate: spot) {
                ZStack {
                    PulseRings(color: .red, size: 46, rings: 2, reach: 3.2)
                    Circle().fill(Color.red.opacity(0.22)).frame(width: 110, height: 110)
                        .overlay(Circle().strokeBorder(Color.red.opacity(0.8), lineWidth: 2))
                    PersonAvatar(driver: who, size: 40, ring: .white)
                }
                .environment(app)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll)).mapAppearance()
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.red.opacity(0.8), lineWidth: 2))
        .overlay(alignment: .topLeading) {
            if let town {
                Label(town, systemImage: "mappin")
                    .font(.rounded(13, .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(10)
            }
        }
        .allowsHitTesting(false)
        .shadow(color: .red.opacity(0.25), radius: 12)
    }

    /// Address, exact spot (to read to 911) and their note, as rows.
    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let address {
                infoRow("mappin.and.ellipse") { Text(address).font(.rounded(16, .semibold)) }
            }
            if let spot {
                if address != nil { Divider().padding(.leading, 44) }
                infoRow("scope") {
                    HStack(spacing: 10) {
                        Text(Self.coordinates(spot)).font(.rounded(16, .semibold)).monospacedDigit()
                        Button {
                            UIPasteboard.general.string = Self.coordinates(spot)
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc.fill")
                                .font(.rounded(13, .bold)).foregroundStyle(Color.brand)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color.brand.opacity(0.15), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copy the exact location \(Self.coordinates(spot))")
                    }
                }
            } else {
                infoRow("location.slash") {
                    Text("Their location didn't come through").font(.rounded(15, .semibold)).foregroundStyle(Color.important)
                }
            }
            if !event.message.isEmpty {
                Divider().padding(.leading, 44)
                infoRow(event.message.contains("%") ? "battery.50" : "text.bubble") {
                    Text(event.message).font(.rounded(14)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func infoRow(_ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.rounded(17, .medium)).foregroundStyle(.secondary).frame(width: 30)
            content()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
    }

    private func bigButton(_ title: String, _ symbol: String, fill: LinearGradient, glow: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.rounded(17, .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: glow.opacity(0.35), radius: 10, y: 4)
    }
}


/// Rings that grow out from the middle and fade, over and over.
/// Still (just faint rings) for people who turn on Reduce Motion.
struct PulseRings: View {
    var color: Color
    /// The size the rings start at.
    var size: CGFloat
    var rings = 3
    /// How big they grow (times their start size).
    var reach: CGFloat = 1.9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            ZStack {
                ForEach(0..<rings, id: \.self) { n in
                    Circle().stroke(color.opacity(0.35 - Double(n) * 0.1), lineWidth: 2)
                        .frame(width: size * (1.2 + CGFloat(n) * 0.25), height: size * (1.2 + CGFloat(n) * 0.25))
                }
            }
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<rings, id: \.self) { n in
                        let phase = (t / 2.4 + Double(n) / Double(rings)).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .stroke(color.opacity(0.6 * (1 - phase)), lineWidth: 2.5)
                            .background(Circle().fill(color.opacity(0.12 * (1 - phase))))
                            .frame(width: size, height: size)
                            .scaleEffect(1 + (reach - 1) * phase)
                    }
                }
            }
        }
    }
}
