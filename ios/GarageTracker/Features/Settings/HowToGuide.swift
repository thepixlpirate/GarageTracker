import SwiftUI

/// Settings › How to use GarageTracker: swipe through the main features,
/// each with a picture and the steps to do it.
struct HowToGuide: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    struct Page: Identifiable {
        let id: Int
        let title: String
        let intro: String
        let symbols: [String]
        let tint: Color
        let steps: [String]
        var tip: (symbol: String, text: String)?
    }

    static let pages: [Page] = [
        Page(id: 0, title: "Welcome to GarageTracker",
             intro: "Your family on one private map, and a garage that keeps every vehicle maintained. No ads, no selling data, no account with us.",
             symbols: ["mappin.circle.fill", "person.2.fill", "car.fill"], tint: .blue,
             steps: [
                "Allow location \"Always\" so your family can see you even when the app is closed.",
                "Turn on notifications for arrivals, SOS alerts and reminders.",
                "Invite your family: Settings › Members › Invite. They join with the link.",
                "Got an invite later? Tap the link, or tap the group name on the map › Join. Everything of yours stays.",
             ]),
        Page(id: 1, title: "The family map",
             intro: "See where everyone is, how fast they're going and how much battery they have.",
             symbols: ["map.fill", "person.crop.circle.fill", "battery.75percent"], tint: .cyan,
             steps: [
                "Open the Map tab and tap someone's face to open their card.",
                "Their card shows where they are, their latest drive, and buttons like Ring phone.",
                "Tap the square button on the map to fit everyone on the screen.",
             ],
             tip: ("hand.raised.fill", "Need a break? Settings › Location sharing lets you pause or show only your area.")),
        Page(id: 2, title: "Places and arrivals",
             intro: "Save the spots that matter, like home, work and school, and get told when people come and go.",
             symbols: ["house.fill", "mappin.and.ellipse", "bell.badge.fill"], tint: .indigo,
             steps: [
                "When someone is somewhere new, touch and hold their card and choose Save this spot as a place. Or add one in Settings › Places and alerts.",
                "Give it a name and set how big its circle is.",
                "Tap its picture to choose a 3D look that's easy to spot on the map.",
                "Choose who you're told about in Settings › Notifications.",
             ]),
        Page(id: 3, title: "SOS and crash help",
             intro: "Get help from your family fast, with your exact location.",
             symbols: ["sos", "location.fill", "phone.fill"], tint: .red,
             steps: [
                "Tap the red SOS button on the Map. A short countdown lets you cancel if it was a mistake.",
                "Everyone you picked gets an alarm with your address, exact location and battery.",
                "When you're safe, tap I'm OK. Everyone is told right away.",
             ],
             tip: ("car.side.rear.and.collision.and.car.side.front", "Crash detection: after a hard crash you get 60 seconds to say you're fine. If you don't answer, SOS goes out for you. Set it up in Settings › SOS and crash detection.")),
        Page(id: 4, title: "Your garage",
             intro: "Every vehicle's services, fill-ups, charges, reminders and documents in one place.",
             symbols: ["car.2.fill", "wrench.and.screwdriver.fill", "fuelpump.fill"], tint: .blue,
             steps: [
                "In the Garage tab, tap + and scan the VIN, or pick the make and model.",
                "Log service: pick the jobs and add the odometer and cost. Take a photo of the receipt and it fills those in for you.",
                "Add fill-up (or Add charge for electric): the gallons or kWh and the price.",
                "Reminders move ahead on their own, and you get a heads-up when something is due.",
             ]),
        Page(id: 5, title: "Share a vehicle",
             intro: "Keep each other's vehicles maintained, without showing them to everyone.",
             symbols: ["car.fill", "person.2.fill", "checkmark.circle.fill"], tint: .teal,
             steps: [
                "Open the vehicle and tap the edit button at the top.",
                "Under Who can see this, turn on the people you want.",
                "It shows in their garage as shared by you. They can log services and fill-ups; only you can change its details or delete it.",
             ]),
        Page(id: 6, title: "Drives and driving scores",
             intro: "Every drive is saved, with speeding, phone use and hard braking marked on the route.",
             symbols: ["road.lanes", "gauge.with.dots.needle.67percent", "rosette"], tint: .purple,
             steps: [
                "Open the Activity tab to see this week's score and how it's trending.",
                "Tap Speeding, or a day in the chart, to find those drives.",
                "Open a drive and press play to watch it back. Red is speeding and purple is hard braking.",
             ],
             tip: ("rosette", "Badges for safe driving and keeping up with maintenance only show up when you're parked, never while driving.")),
        Page(id: 7, title: "Private by design",
             intro: "Your locations are end-to-end encrypted in your own iCloud. Nobody else can see them, not even us.",
             symbols: ["lock.icloud.fill", "server.rack", "hand.raised.fill"], tint: .green,
             steps: [
                "Everything works with just iCloud. There's nothing to set up.",
                "Want a long-term history and a family website? Add your own server in Settings › Your own server.",
                "Delete everything any time in Settings › Privacy and security.",
             ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Self.pages) { item in
                    ScrollView {
                        pageView(item).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 6) {
                ForEach(Self.pages) { item in
                    Capsule()
                        .fill(item.id == page ? Color.brand : Color.secondary.opacity(0.3))
                        .frame(width: item.id == page ? 18 : 6, height: 6)
                }
            }
            .animation(.snappy, value: page)
            .padding(.vertical, 10)

            HStack {
                if page > 0 {
                    Button("Back") { withAnimation { page -= 1 } }.buttonStyle(.pill(.soft))
                }
                Button(page == Self.pages.count - 1 ? "Done" : "Next") {
                    if page == Self.pages.count - 1 { dismiss() } else { withAnimation { page += 1 } }
                }
                .buttonStyle(.pill(.strong))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .background(Color.hubBackground)
        .navigationTitle("How to use GarageTracker")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
    }

    private func pageView(_ item: Page) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            art(item)
            Text(item.title).font(.rounded(24, .bold))
            Text(item.intro).font(.rounded(15)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(item.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)")
                            .font(.rounded(13, .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.brand, in: Circle())
                        Text(step).font(.rounded(15)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 2)
            if let tip = item.tip {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: tip.symbol).font(.rounded(16, .semibold))
                        .foregroundStyle(item.tint == .red ? Color.red : Color.brand)
                    Text(tip.text).font(.rounded(13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    /// A simple picture for the page: three symbols on a colored card.
    private func art(_ item: Page) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [item.tint.opacity(0.85), item.tint.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(spacing: 18) {
                ForEach(Array(item.symbols.enumerated()), id: \.offset) { i, symbol in
                    Image(systemName: symbol)
                        .font(.system(size: i == 1 ? 52 : 34, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: i == 1 ? 96 : 66, height: i == 1 ? 96 : 66)
                        .background(.white.opacity(i == 1 ? 0.22 : 0.14), in: Circle())
                }
            }
        }
        .frame(height: 170)
        .accessibilityHidden(true)
    }
}
