import SwiftData
import SwiftUI
import UIKit

/// One day on someone's timeline: where they stayed and where they drove.
struct TimelineDay: Identifiable, Equatable {
    let date: Date
    let stops: [HistoryDay.Stop]
    let drives: [DayDrive]
    var id: Date { date }
    var isEmpty: Bool { stops.isEmpty && drives.isEmpty }

    static func == (a: TimelineDay, b: TimelineDay) -> Bool {
        a.date == b.date && a.stops == b.stops && a.drives.map(\.id) == b.drives.map(\.id)
    }
}

/// The day whose heading has scrolled up to the top of the panel. The panel
/// shows it where the person's name was, like Life360.
struct StickyDayKey: PreferenceKey {
    static var defaultValue: Date? = nil
    static func reduce(value: inout Date?, nextValue: () -> Date?) { value = nextValue() ?? value }
}

/// Where each day heading sits in the panel's scroll area.
struct DayHeadingKey: PreferenceKey {
    static var defaultValue: [Date: CGFloat] = [:]
    static func reduce(value: inout [Date: CGFloat], nextValue: () -> [Date: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

extension Notification.Name {
    /// The panel's date was tapped: open the calendar.
    static let timelineCalendar = Notification.Name("timeline.calendar")
    /// The timeline wants the panel all the way up (to scroll to a day).
    static let timelineExpand = Notification.Name("timeline.expand")
}

/// "Fri · Jan 1", with a little calendar button. Tap it to pick a day.
struct DayPill: View {
    let date: Date
    var trailing: String? = nil
    var action: () -> Void = {}

    static func title(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today · \(date.formatted(.dateTime.month(.abbreviated).day()))" }
        if cal.isDateInYesterday(date) { return "Yesterday · \(date.formatted(.dateTime.month(.abbreviated).day()))" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .replacingOccurrences(of: ", ", with: " · ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.rounded(14, .semibold)).foregroundStyle(Color.brand)
                Text(Self.title(date)).font(.rounded(15, .bold)).foregroundStyle(.primary)
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.rounded(11, .bold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Self.title(date)). Pick another day")
    }
}

/// A month calendar with a dot on each day they drove. Pick a day to jump there.
struct TimelineCalendarSheet: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let selected: Date
    let earliest: Date
    let driveDays: Set<DateComponents>
    let pick: (Date) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                DriveCalendar(selected: selected, earliest: earliest, driveDays: driveDays) { day in
                    pick(day)
                    dismiss()
                }
                HStack(spacing: 6) {
                    Circle().fill(Color.brand).frame(width: 7, height: 7)
                    Text("A drive that day").font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle("\(name)'s days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// UIKit's calendar, since it can put a dot under chosen days.
private struct DriveCalendar: UIViewRepresentable {
    let selected: Date
    let earliest: Date
    let driveDays: Set<DateComponents>
    let pick: (Date) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = .current
        view.tintColor = UIColor(Color.brand)
        view.availableDateRange = DateInterval(start: Calendar.current.startOfDay(for: earliest), end: Date())
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        let day = Calendar.current.dateComponents([.year, .month, .day], from: selected)
        selection.setSelected(day, animated: false)
        view.selectionBehavior = selection
        view.visibleDateComponents = day
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        return view
    }

    /// As tall as the month needs (six rows of days in some months), so
    /// nothing is cut off at the bottom.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? 360
        let fit = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                 withHorizontalFittingPriority: .required,
                                                 verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: max(fit.height, 470))
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        context.coordinator.parent = self
        view.reloadDecorations(forDateComponents: Array(driveDays), animated: true)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: DriveCalendar
        init(_ parent: DriveCalendar) { self.parent = parent }

        func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            let key = DateComponents(year: dateComponents.year, month: dateComponents.month, day: dateComponents.day)
            return parent.driveDays.contains(key) ? .default(color: UIColor(Color.brand), size: .medium) : nil
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard let dateComponents, let date = Calendar.current.date(from: dateComponents) else { return }
            parent.pick(date)
        }
    }
}

extension AppModel {
    /// Days someone drove (about the last 90), for the calendar's dots.
    func driveDays(userId: Int) async -> Set<DateComponents> {
        let cal = Calendar.current
        func key(_ date: Date) -> DateComponents { cal.dateComponents([.year, .month, .day], from: date) }
        if isDemo { return [key(Date()), key(Date().addingTimeInterval(-86_400))] }
        var days = Set<DateComponents>()
        // Your own drives are on this phone.
        if userId == profile?.userId {
            let since = Date().addingTimeInterval(-90 * 86_400)
            let trips = (try? localStore.mainContext.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.start >= since }))) ?? []
            days.formUnion(trips.map { key($0.start) })
        }
        if let client = familyClient {
            struct Days: Decodable { let days: [String] }
            let offset = -TimeZone.current.secondsFromGMT() / 60
            if let found: Days = try? await client.get("/api/driving/days?user_id=\(userId)&days=90&tz_offset_minutes=\(offset)") {
                let parse = DateFormatter()
                parse.dateFormat = "yyyy-MM-dd"
                parse.calendar = cal
                parse.timeZone = .current
                days.formUnion(found.days.compactMap { parse.date(from: $0) }.map(key))
            }
        }
        return days
    }
}
