import Foundation

/// The span of time a report covers, picked on the Reports screen. Holds the date math
/// (which days a period covers, how its chart is split into bars, what it's compared
/// with) so it can be tested without any views.
enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, quarter, halfYear, year

    var id: String { rawValue }

    /// The picker's label, short like the Health app's (D W M 6M Y).
    var shortLabel: String {
        switch self {
        case .day: "D"
        case .week: "W"
        case .month: "M"
        case .quarter: "Q"
        case .halfYear: "6M"
        case .year: "Y"
        }
    }

    var name: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .quarter: "Quarter"
        case .halfYear: "Half Year"
        case .year: "Year"
        }
    }

    /// The period as a word in a sentence ("vs last week").
    var noun: String {
        switch self {
        case .halfYear: "half year"
        default: name.lowercased()
        }
    }

    /// What a category's arrow compares with ("vs last week", "vs the day before").
    var previousPhrase: String {
        self == .day ? "the day before" : "last \(noun)"
    }

    /// How far Previous and Next move.
    var step: (component: Calendar.Component, value: Int) {
        switch self {
        case .day: (.day, 1)
        case .week: (.day, 7)
        case .month: (.month, 1)
        case .quarter: (.month, 3)
        case .halfYear: (.month, 6)
        case .year: (.year, 1)
        }
    }

    /// One bar of the chart. A single day has no chart.
    var bucketUnit: Calendar.Component? {
        switch self {
        case .day: nil
        case .week, .month: .day
        case .quarter: .weekOfYear
        case .halfYear, .year: .month
        }
    }

    /// The label for the average of the chart's bars.
    var averageLabel: String? {
        switch self {
        case .day: nil
        case .week, .month: "Daily average"
        case .quarter: "Weekly average"
        case .halfYear, .year: "Monthly average"
        }
    }

    // MARK: Dates

    /// The period that contains `date`: that day, week, month, quarter (Jan–Mar, Apr–Jun,
    /// ...), half year (Jan–Jun, Jul–Dec) or year.
    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let fallback = DateInterval(start: date, duration: 0)
        switch self {
        case .day: return calendar.dateInterval(of: .day, for: date) ?? fallback
        case .week: return calendar.dateInterval(of: .weekOfYear, for: date) ?? fallback
        case .month: return calendar.dateInterval(of: .month, for: date) ?? fallback
        case .year: return calendar.dateInterval(of: .year, for: date) ?? fallback
        case .quarter, .halfYear:
            // Calendar's own .quarter isn't reliable, so count months.
            let length = self == .quarter ? 3 : 6
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let month = parts.month else { return fallback }
            let firstMonth = (month - 1) / length * length + 1
            guard let start = calendar.date(from: DateComponents(year: year, month: firstMonth, day: 1)),
                  let end = calendar.date(byAdding: .month, value: length, to: start)
            else { return fallback }
            return DateInterval(start: start, end: end)
        }
    }

    /// The date to show after moving `offset` periods from `anchor` (negative is earlier).
    /// Landing back on the period that holds today snaps to today, so switching to a
    /// shorter period then shows the current day, week or month.
    func moving(_ anchor: Date, by offset: Int, now: Date = .now, calendar: Calendar = .current) -> Date {
        let moved = calendar.date(byAdding: step.component, value: step.value * offset, to: anchor) ?? anchor
        return interval(containing: now, calendar: calendar).contains(moved) ? now : moved
    }

    /// Whether the period after `interval` has started, so Next has somewhere to go.
    func hasNext(after interval: DateInterval, now: Date = .now) -> Bool {
        interval.end <= now
    }

    /// The start of the bar that `date` falls in.
    func bucketStart(for date: Date, calendar: Calendar = .current) -> Date? {
        guard let unit = bucketUnit else { return nil }
        return calendar.dateInterval(of: unit, for: date)?.start
    }

    /// The starts of the chart's bars: every day, week or month that overlaps `interval`.
    /// A quarter's first and last weeks can start or end outside it.
    func bucketStarts(in interval: DateInterval, calendar: Calendar = .current) -> [Date] {
        guard let unit = bucketUnit, var cursor = calendar.dateInterval(of: unit, for: interval.start)?.start
        else { return [] }
        var starts: [Date] = []
        while cursor < interval.end {
            starts.append(cursor)
            guard let next = calendar.dateInterval(of: unit, for: cursor)?.end, next > cursor else { break }
            cursor = next
        }
        return starts
    }

    /// Adds up `entries` (dated amounts in cents) into the chart's bars. Entries outside
    /// `interval` are left out.
    func bucketTotals(_ entries: [(date: Date, cents: Int64)], in interval: DateInterval,
                      calendar: Calendar = .current) -> [(start: Date, cents: Int64)] {
        var totals: [Date: Int64] = [:]
        for entry in entries where entry.date >= interval.start && entry.date < interval.end {
            guard let start = bucketStart(for: entry.date, calendar: calendar) else { continue }
            totals[start, default: 0] += entry.cents
        }
        return bucketStarts(in: interval, calendar: calendar).map { (start: $0, cents: totals[$0] ?? 0) }
    }

    /// The average bar: from the first bar with spending through the last one that has
    /// started. Bars before any spending (a budget started mid-year) and bars still to
    /// come don't pull the average down; quiet days in between do.
    static func average(of buckets: [(start: Date, cents: Int64)], now: Date = .now) -> Int64 {
        guard let first = buckets.firstIndex(where: { $0.cents != 0 }),
              let last = buckets.lastIndex(where: { $0.start <= now }),
              last >= first
        else { return 0 }
        let span = buckets[first...last]
        return span.reduce(0) { $0 + $1.cents } / Int64(span.count)
    }

    /// What a category's arrow compares: this period with the one before. While the
    /// period is still going, only the days so far are compared with the same number of
    /// days at the start of the period before, so the 22nd isn't compared with a whole month.
    struct Comparison: Equatable {
        let current: DateInterval
        let previous: DateInterval
        /// The period is still going, so `current` stops at the end of today.
        let isPartial: Bool
    }

    func comparison(for interval: DateInterval, now: Date = .now, calendar: Calendar = .current) -> Comparison {
        let previousStart = calendar.date(byAdding: step.component, value: -step.value, to: interval.start) ?? interval.start
        let previous = self.interval(containing: previousStart, calendar: calendar)
        guard self != .day, interval.start <= now, now < interval.end,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        else { return Comparison(current: interval, previous: previous, isPartial: false) }
        let end = min(tomorrow, interval.end)
        let days = calendar.dateComponents([.day], from: interval.start, to: end).day ?? 0
        let previousEnd = min(calendar.date(byAdding: .day, value: days, to: previous.start) ?? previous.end, previous.end)
        return Comparison(current: DateInterval(start: interval.start, end: end),
                          previous: DateInterval(start: previous.start, end: previousEnd),
                          isPartial: end < interval.end)
    }

    // MARK: Titles

    /// The period's name in the navigator: "Mon, Dec 21", "Dec 15 – 21", "December 2026",
    /// "Q4 2026", "Jul – Dec 2026" or "2026". Adds the year to days and weeks outside this year.
    func title(for interval: DateInterval, now: Date = .now, calendar: Calendar = .current) -> String {
        let start = interval.start
        let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? start
        let otherYear = calendar.component(.year, from: start) != calendar.component(.year, from: now)
            || calendar.component(.year, from: lastDay) != calendar.component(.year, from: now)
        switch self {
        case .day:
            let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).month(.abbreviated).day()
            return start.formatted(otherYear ? style.year() : style)
        case .week:
            guard lastDay > start else { return start.formatted(.dateTime.month(.abbreviated).day()) }
            let style = Date.IntervalFormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
            return (start..<lastDay).formatted(otherYear ? style.year() : style)
        case .month:
            return start.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).year())
        case .quarter:
            return start.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).quarter(.abbreviated).year())
        case .halfYear:
            guard lastDay > start else { return start.formatted(.dateTime.month(.abbreviated).year()) }
            return (start..<lastDay).formatted(Date.IntervalFormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).year())
        case .year:
            return String(calendar.component(.year, from: start))
        }
    }

    /// A heading like "Spent in December 2026", "Spent on Mon, Dec 21" or "Spent Dec 15 – 21".
    func heading(_ verb: String, for interval: DateInterval, now: Date = .now, calendar: Calendar = .current) -> String {
        let title = title(for: interval, now: now, calendar: calendar)
        switch self {
        case .day: return "\(verb) on \(title)"
        case .week, .halfYear: return "\(verb) \(title)"
        case .month, .quarter, .year: return "\(verb) in \(title)"
        }
    }
}
