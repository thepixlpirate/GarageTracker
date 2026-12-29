import SwiftUI

/// Settings rows with their icon on a little blue tile, like the rest of the
/// app. Red tiles are for what's important (SOS, erasing).
struct TileLabelStyle: LabelStyle {
    var tint: Color = .brand

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
                .font(.rounded(12, .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(
                    LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            configuration.title
                .font(.rounded(14, .medium))
        }
    }
}

extension View {
    /// The app's settings look: soft background, card rows, blue icon tiles.
    func settingsLook() -> some View {
        self
            .labelStyle(TileLabelStyle())
            .scrollContentBackground(.hidden)
            .background(Color.hubBackground)
            .listSectionSpacing(18)
            .fontDesign(.rounded)
            // Section titles bold and easy to see, on every settings page.
            .headerProminence(.increased)
            .tint(.brand)
    }
}

/// One switch in a card: icon tile, bold title, a line saying what it does.
struct SettingSwitchRow: View {
    let title: String
    let detail: String
    let symbol: String
    var tint: Color = .brand
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: symbol)
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.rounded(14, .bold))
                    Text(detail).font(.rounded(11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(.brand)
        .padding(.vertical, 10)
        .padding(.horizontal, 13)
    }
}

/// A titled group of rows on a rounded card.
struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.sentient(18, .bold)).padding(.leading, 6)
            VStack(spacing: 0) {
                content()
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        }
    }
}

// MARK: - Card pages (Privacy and sharing, SOS and crash detection, alerts)

/// A section of a card page: small icon and caps title above, a white card,
/// and a line of help underneath on a soft panel.
struct CardSection<Content: View>: View {
    var symbol: String? = nil
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                HStack(spacing: 7) {
                    if let symbol { Image(systemName: symbol).font(.rounded(14, .semibold)).foregroundStyle(Color.brand) }
                    Text(title).font(.rounded(17, .bold)).foregroundStyle(.primary)
                }
                .padding(.leading, 6)
            }
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) { content() }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
                if let footer {
                    Text(footer)
                        .font(.rounded(13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 12)
                }
            }
            .background(footer == nil ? Color.clear : Color.primary.opacity(0.035),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

/// The rounded icon tile at the start of a card row.
struct CardIcon: View {
    let symbol: String
    var tint: Color = .brand

    var body: some View {
        Image(systemName: symbol)
            .font(.rounded(15, .semibold))
            .foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// One row on a card: icon tile, title (and a small line under it), then
/// whatever goes on the right.
struct CardRow<Trailing: View>: View {
    let symbol: String
    var tint: Color = .brand
    let title: String
    var detail: String? = nil
    var chevron = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            CardIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .semibold)).foregroundStyle(.primary)
                if let detail { Text(detail).font(.rounded(13)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            trailing()
            if chevron {
                Image(systemName: "chevron.right").font(.rounded(13, .semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

extension CardRow where Trailing == EmptyView {
    init(symbol: String, tint: Color = .brand, title: String, detail: String? = nil, chevron: Bool = false) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail, chevron: chevron) { EmptyView() }
    }
}

/// The thin line between rows on a card, starting after the icon.
struct CardDivider: View {
    var body: some View { Divider().padding(.leading, 62) }
}

/// A small pill button for the right side of a row ("+ Create").
struct CardPill: View {
    let title: String
    var symbol: String? = "plus"

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.rounded(12, .bold)) }
            Text(title).font(.rounded(14, .semibold))
        }
        .foregroundStyle(Color.brandDeep)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.brand.opacity(0.14), in: Capsule())
    }
}

extension View {
    /// A scrolling card page on the soft background.
    func cardPage() -> some View {
        self
            .background(Color.hubBackground)
            .tint(.brand)
    }
}
