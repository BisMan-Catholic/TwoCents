import CoreData
import Foundation
import UserNotifications

/// A look back at one finished month: what went over, what was left and where the
/// leftover went. Built from the budget on demand, so nothing new is stored or synced.
struct MonthReview: Hashable, Sendable {
    /// One category's result for the month.
    struct Line: Identifiable, Hashable, Sendable {
        let id: UUID
        let name: String
        let emoji: String
        /// How much over (in `over`) or how much was left (in `left`).
        let cents: Int64
    }

    /// Where part of the leftover ended up.
    struct Use: Identifiable, Hashable, Sendable {
        enum Kind: Hashable, Sendable {
            /// Moved into a goal (Leftover to Savings).
            case goal(String)
            /// Stays in categories that roll over into the next month.
            case rollover
            /// Not moved anywhere yet.
            case notMoved
        }
        var id: String {
            switch kind {
            case .goal(let name): "goal-\(name)"
            case .rollover: "rollover"
            case .notMoved: "not-moved"
            }
        }
        let kind: Kind
        let cents: Int64
    }

    let month: Date
    let householdName: String
    let budgetCents: Int64
    let spentCents: Int64
    /// Income logged in the month; nil when none was logged.
    let incomeCents: Int64?
    /// Categories that went over, most over first.
    let over: [Line]
    /// Categories with money left, most left first.
    let left: [Line]
    /// Income minus spending when income was logged, otherwise budget minus spending.
    /// Negative when more went out than came in (or than was budgeted).
    let leftoverCents: Int64
    /// Where the leftover went. Empty when nothing was left over.
    let uses: [Use]

    var remainingCents: Int64 { budgetCents - spentCents }
    /// True when the leftover is measured against income rather than the budget.
    var leftoverIsFromIncome: Bool { (incomeCents ?? 0) > 0 }
    /// Nothing budgeted and nothing spent: there's nothing to look back on.
    var isEmpty: Bool { budgetCents == 0 && spentCents == 0 }

    /// "November" in the same year, "November 2025" otherwise.
    func monthName(relativeTo now: Date = .now, calendar: Calendar = .current) -> String {
        let sameYear = calendar.isDate(month, equalTo: now, toGranularity: .year)
        return month.formatted(sameYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    /// Pure calculation, so it can be tested with made-up numbers.
    /// - Parameters:
    ///   - rolloverIDs: categories that roll their leftover into the next month.
    ///   - sweeps: leftover moved into goals for this month, by goal name.
    static func make(summary: MonthSummary, rolloverIDs: Set<UUID>,
                     sweeps: [(goal: String, cents: Int64)]) -> MonthReview {
        let budgeted = summary.categories.filter { $0.limitCents > 0 || $0.carryCents != 0 }
        let over = budgeted.filter(\.isOver)
            .map { Line(id: $0.id, name: $0.name, emoji: $0.emoji, cents: -$0.remainingCents) }
            .sorted { $0.cents > $1.cents }
        let left = budgeted.filter { $0.remainingCents > 0 }
            .map { Line(id: $0.id, name: $0.name, emoji: $0.emoji, cents: $0.remainingCents) }
            .sorted { $0.cents > $1.cents }

        let income = summary.incomeCents ?? 0
        let leftover = income > 0 ? income - summary.totalSpentCents : summary.totalRemainingCents

        var uses: [Use] = []
        if leftover > 0 {
            var unaccounted = leftover
            // Several moves into the same goal read as one line.
            var byGoal: [String: Int64] = [:]
            var order: [String] = []
            for sweep in sweeps where sweep.cents > 0 {
                if byGoal[sweep.goal] == nil { order.append(sweep.goal) }
                byGoal[sweep.goal, default: 0] += sweep.cents
            }
            for goal in order {
                let cents = byGoal[goal] ?? 0
                uses.append(Use(kind: .goal(goal), cents: cents))
                unaccounted -= cents
            }
            let rolled = summary.categories
                .filter { rolloverIDs.contains($0.id) && $0.remainingCents > 0 }
                .reduce(Int64(0)) { $0 + $1.remainingCents }
            let rolledUse = min(rolled, max(unaccounted, 0))
            if rolledUse > 0 {
                uses.append(Use(kind: .rollover, cents: rolledUse))
                unaccounted -= rolledUse
            }
            if unaccounted > 0 { uses.append(Use(kind: .notMoved, cents: unaccounted)) }
        }

        return MonthReview(month: summary.month, householdName: summary.householdName,
                           budgetCents: summary.totalLimitCents, spentCents: summary.totalSpentCents,
                           incomeCents: income > 0 ? income : nil,
                           over: over, left: left, leftoverCents: leftover, uses: uses)
    }

    /// How a use of the leftover reads: "Moved to 🏖️ Vacation".
    func label(for use: Use, calendar: Calendar = .current) -> String {
        switch use.kind {
        case .goal(let name): return "Moved to \(name)"
        case .rollover:
            let next = calendar.date(byAdding: .month, value: 1, to: month) ?? month
            return "Rolled over into \(next.formatted(.dateTime.month(.wide)))"
        case .notMoved: return "Not moved anywhere"
        }
    }

    /// The review as plain text, for sharing outside Messages.
    func shareText(now: Date = .now) -> String {
        func money(_ cents: Int64) -> String { Money.format(cents, showCents: false) }
        var lines = ["\(householdName): \(monthName(relativeTo: now)) review"]
        lines.append(remainingCents >= 0
                     ? "Spent \(money(spentCents)) of \(money(budgetCents)), \(money(remainingCents)) left."
                     : "Spent \(money(spentCents)) of \(money(budgetCents)), \(money(-remainingCents)) over.")
        if !over.isEmpty {
            lines.append("Went over: " + over.map { "\($0.emoji) \($0.name) \(money($0.cents))" }.joined(separator: ", "))
        }
        if !left.isEmpty {
            lines.append("Money left: " + left.prefix(5).map { "\($0.emoji) \($0.name) \(money($0.cents))" }.joined(separator: ", "))
        }
        if leftoverCents > 0 {
            let uses = self.uses.map { "\(label(for: $0)): \(money($0.cents))" }.joined(separator: "; ")
            lines.append("Left over: \(money(leftoverCents)). \(uses).")
        } else if leftoverCents < 0 {
            lines.append(leftoverIsFromIncome
                         ? "\(money(-leftoverCents)) more went out than came in."
                         : "\(money(-leftoverCents)) more was spent than budgeted.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Bubble link

    /// The link a review bubble in Messages carries: twocents://review?month=2026-11
    var url: URL {
        var components = URLComponents()
        components.scheme = "twocents"
        components.host = "review"
        components.queryItems = [URLQueryItem(name: "month", value: Self.key(for: month))]
        return components.url!
    }

    /// The month a review link points to.
    static func month(from url: URL?, calendar: Calendar = .current) -> Date? {
        guard let url, url.scheme == "twocents", url.host == "review",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "month" })?.value else { return nil }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1))
    }

    /// "2026-11"
    static func key(for month: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: month)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
}

@MainActor
extension BudgetStore {
    /// The review of one month of this budget.
    static func monthReview(for household: Household, month: Date) -> MonthReview {
        let summary = summary(for: household, month: month)
        let rolloverIDs = Set(household.activeCategories.filter(\.rolloverEnabled).compactMap(\.id))
        let request = GoalContribution.request()
        request.predicate = NSPredicate(format: "household == %@ AND sweepMonth == %@",
                                        household, MonthReview.key(for: month))
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: true)]
        let sweeps = ((try? context.fetch(request)) ?? []).map { entry in
            (goal: entry.goal.map { "\($0.displayEmoji) \($0.displayName)" } ?? "a goal", cents: entry.amountCents)
        }
        return .make(summary: summary, rolloverIDs: rolloverIDs, sweeps: sweeps)
    }
}

/// When the month-end review shows up: a notification at 9 AM on the 1st, and a card on
/// the Budget tab until you open it or put it away. Only the iPhone app schedules it.
@MainActor
enum MonthReviewReminder {
    static let notificationID = "month-review"

    private static var defaults: UserDefaults { AppConfig.sharedDefaults }
    private static var isMainApp: Bool { AppConfig.processAuthor == "app" && !ScreenshotMode.isActive }

    private static func seenKey(_ household: Household, _ month: Date) -> String {
        "monthReviewSeen.\(household.id?.uuidString ?? "budget").\(MonthReview.key(for: month))"
    }

    /// Last month, while the review is on and hasn't been opened or put away on this device.
    static func pendingMonth(for household: Household, now: Date = .now) -> Date? {
        guard household.isEnabled(.monthReview),
              let last = Calendar.current.date(byAdding: .month, value: -1,
                                               to: BudgetStore.monthInterval(for: now).start),
              !defaults.bool(forKey: seenKey(household, last)),
              !BudgetStore.expenses(in: household, month: last).isEmpty
        else { return nil }
        return last
    }

    static func markSeen(_ household: Household, month: Date) {
        defaults.set(true, forKey: seenKey(household, month))
    }

    /// Schedules the next 1st-of-the-month notification, or removes it when the review is off.
    static func schedule(for household: Household?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        guard isMainApp, let household, household.isEnabled(.monthReview) else { return }
        let calendar = Calendar.current
        let thisMonth = BudgetStore.monthInterval(for: .now).start
        func nineAM(on day: Date) -> Date? { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) }
        var fire = nineAM(on: thisMonth)
        if let date = fire, date <= .now,
           let next = calendar.date(byAdding: .month, value: 1, to: thisMonth) {
            fire = nineAM(on: next)
        }
        guard let fire, let reviewed = calendar.date(byAdding: .month, value: -1, to: fire) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your \(reviewed.formatted(.dateTime.month(.wide))) review is ready"
        content.body = "See what went over, what was left and where the leftover went."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger))
    }
}
