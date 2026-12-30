import SwiftUI

/// The colors for badges: blues by group, and a ring per level (green for a year).
enum BadgeLook {
    static func fill(_ group: BadgeDef.Group) -> Color {
        switch group {
        case .driving: return Color(red: 0.18, green: 0.37, blue: 0.82)
        case .care: return Color(red: 0.11, green: 0.24, blue: 0.56)
        case .logging: return Color(red: 0.36, green: 0.55, blue: 0.94)
        case .setup: return Color(red: 0.23, green: 0.48, blue: 0.84)
        }
    }

    /// Ring for a level: light, brighter, brand blue, then green for a year.
    static func ring(_ level: Int, of levels: Int) -> Color {
        if levels == 1 { return level >= 1 ? Color(red: 0.2, green: 0.72, blue: 0.4) : .clear }
        switch level {
        case 1: return Color(red: 0.73, green: 0.78, blue: 0.9)
        case 2: return Color(red: 0.56, green: 0.69, blue: 0.95)
        case 3: return Color(red: 0.18, green: 0.37, blue: 0.82)
        case 4...: return Color(red: 0.2, green: 0.72, blue: 0.4)
        default: return .clear
        }
    }
}

/// A badge's icon: colored when earned, gray with progress when not.
struct BadgeIcon: View {
    let progress: BadgeProgress
    var size: CGFloat = 52

    var body: some View {
        let earned = progress.level > 0
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(earned ? BadgeLook.fill(progress.def.group) : Color.chip)
            Image(systemName: progress.def.symbol)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(earned ? Color.white : Color.secondary.opacity(0.6))
        }
        .frame(width: size, height: size)
        .overlay {
            if earned {
                RoundedRectangle(cornerRadius: size * 0.3 + 3, style: .continuous)
                    .strokeBorder(BadgeLook.ring(progress.level, of: progress.def.goals.count), lineWidth: 3)
                    .padding(-4)
            }
        }
        .padding(4)
        .accessibilityHidden(true)
    }
}

/// The Badges card on your Driving Insights: a few badges and what's next.
struct BadgesCard: View {
    let badges: [BadgeProgress]

    private var earnedCount: Int { badges.filter { $0.level > 0 }.count }
    /// Most recently earned first, then the closest to earning.
    private var shown: [BadgeProgress] {
        let earned = badges.filter { $0.level > 0 }.sorted { ($0.earnedAt ?? .distantPast) > ($1.earnedAt ?? .distantPast) }
        let next = badges.filter { $0.level == 0 }.sorted { $0.toNext > $1.toNext }
        return Array((earned + next).prefix(4))
    }
    private var nextUp: BadgeProgress? {
        badges.filter { !$0.done && !$0.def.oneTime }.max { $0.toNext < $1.toNext }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink { BadgesView(badges: badges) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Badges").font(.rounded(17, .bold))
                        Spacer()
                        Text("See all · \(earnedCount) of \(badges.count)")
                            .font(.rounded(13, .semibold)).foregroundStyle(Color.brand)
                        Image(systemName: "chevron.right").font(.rounded(12, .bold)).foregroundStyle(.tertiary)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(shown) { badge in
                            VStack(spacing: 4) {
                                BadgeIcon(progress: badge, size: 48)
                                Text(badge.def.title).font(.rounded(10, .semibold))
                                    .foregroundStyle(badge.level > 0 ? .primary : .secondary)
                                    .lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)

            if let nextUp {
                HStack(spacing: 12) {
                    BadgeIcon(progress: BadgeProgress(def: nextUp.def, level: 0, toNext: 0, progressText: "", earnedAt: nil), size: 40)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Next up: \(nextUp.def.title) · \(nextUp.def.goalText(nextUp.level + 1))")
                            .font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        ProgressView(value: nextUp.toNext).tint(Color.brand)
                        Text(nextUp.progressText).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Text("Only you see your badges.").font(.rounded(11)).foregroundStyle(.secondary)
        }
    }
}

/// Every badge, by group.
struct BadgesView: View {
    let badges: [BadgeProgress]
    @State private var open: BadgeProgress?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(BadgeDef.Group.allCases, id: \.self) { group in
                    let items = badges.filter { $0.def.group == group }
                    if !items.isEmpty {
                        Text(group.rawValue.uppercased()).font(.rounded(12, .bold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(items) { badge in
                                Button { open = badge } label: { tile(badge) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                Text("Only you see your badges. Nothing about them ever shows while you're driving.")
                    .font(.rounded(12)).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
        .sheet(item: $open) { badge in
            BadgeDetail(badge: badge).presentationDetents([.medium, .large])
        }
    }

    private func tile(_ badge: BadgeProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            BadgeIcon(progress: badge, size: 40)
            Text(badge.def.title).font(.rounded(13, .bold)).lineLimit(2)
            if badge.level > 0, let at = badge.earnedAt {
                Text(badge.def.oneTime ? "Earned \(at.formatted(.dateTime.month(.abbreviated).day()))"
                     : "\(badge.def.goalText(badge.level)) · \(at.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.rounded(11, .semibold)).foregroundStyle(Color.brand)
            } else {
                Text(badge.def.oneTime ? badge.def.what : badge.progressText)
                    .font(.rounded(11)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// One badge: what earns it and each level.
struct BadgeDetail: View {
    let badge: BadgeProgress

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                BadgeIcon(progress: badge, size: 84).padding(.top, 20)
                Text(badge.def.title).font(.rounded(22, .bold))
                Text(badge.def.what).font(.rounded(15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if !badge.def.oneTime {
                    VStack(spacing: 0) {
                        ForEach(1...badge.def.goals.count, id: \.self) { level in
                            HStack(spacing: 12) {
                                Circle().strokeBorder(BadgeLook.ring(level, of: badge.def.goals.count), lineWidth: 4)
                                    .frame(width: 22, height: 22)
                                Text(badge.def.goalText(level)).font(.rounded(15, .semibold))
                                Spacer()
                                if badge.level >= level {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.2, green: 0.72, blue: 0.4))
                                } else if badge.level + 1 == level {
                                    Text(badge.progressText).font(.rounded(12)).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 10)
                            if level < badge.def.goals.count { Divider() }
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    Text(badge.level > 0 ? "Earned" : "Not earned yet")
                        .font(.rounded(15, .bold))
                        .foregroundStyle(badge.level > 0 ? Color(red: 0.2, green: 0.72, blue: 0.4) : .secondary)
                }
            }
            .padding(20)
        }
        .fontDesign(.rounded)
    }
}

/// "New badge" card, shown only once you're parked. No sound.
struct NewBadgeCard: View {
    let badge: BadgeProgress
    let dismiss: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showAll = false

    var body: some View {
        HStack(spacing: 12) {
            BadgeIcon(progress: badge, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("New badge").font(.rounded(12, .bold)).foregroundStyle(Color.brand)
                Text(badge.def.oneTime ? badge.def.title : "\(badge.def.title) · \(badge.def.goalText(badge.level))")
                    .font(.rounded(15, .bold)).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.rounded(13, .bold)).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30).background(Color.chip, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .contentShape(Rectangle())
        .onTapGesture { showAll = true }
        .sheet(isPresented: $showAll, onDismiss: dismiss) {
            NavigationStack {
                BadgesView(badges: app.badges)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { showAll = false } label: { Image(systemName: "xmark") }
                                .accessibilityLabel("Close")
                        }
                    }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows all your badges")
    }
}
