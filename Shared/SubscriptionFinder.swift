import CoreData
import Foundation

// Subscription finder: spots charges that repeat (same merchant, about the same amount,
// on a regular schedule) in imported and logged expenses, lists them with what they cost
// a year, and flags a price increase.
//
// There's no schema change: what you decide about a subscription (it is one, or ignore it)
// is kept in a hidden `MerchantRule` whose key starts with "subscription.", the way the
// overall budget lives in a hidden category. Real merchant keys are letters and digits
// only, so these never clash with one. Turning a subscription into a recurring bill uses
// the existing `RecurringBill`.

// MARK: - Detecting (pure, no Core Data)

/// One charge the finder looks at.
struct SubscriptionCharge: Hashable, Sendable {
    let id: String
    /// The merchant's group key (`MerchantNames.groupKey` of its shown name), so a store's
    /// different raw names count as one merchant.
    let merchantKey: String
    /// The merchant as Two Cents shows it.
    let merchantName: String
    /// The name on the statement, kept so a bill made from it matches future imports.
    let rawMerchant: String
    let amountCents: Int64
    let date: Date
}

enum SubscriptionCadence: String, CaseIterable, Sendable {
    case monthly, quarterly, yearly

    /// Days allowed between two charges (billing dates drift with weekends and month lengths).
    var gapRange: ClosedRange<Int> {
        switch self {
        case .monthly: 25...35
        case .quarterly: 84...98
        case .yearly: 350...380
        }
    }

    /// How many charges in a row it takes to call it a subscription.
    var minimumCharges: Int {
        switch self {
        case .monthly, .quarterly: 3
        case .yearly: 2
        }
    }

    var perYear: Int64 {
        switch self {
        case .monthly: 12
        case .quarterly: 4
        case .yearly: 1
        }
    }

    var months: Int {
        switch self {
        case .monthly: 1
        case .quarterly: 3
        case .yearly: 12
        }
    }

    /// After this many days without a charge, it has probably been cancelled.
    var staleAfterDays: Int { gapRange.upperBound + 10 }

    var label: String {
        switch self {
        case .monthly: "Monthly"
        case .quarterly: "Every 3 months"
        case .yearly: "Yearly"
        }
    }

    /// "a month", "every 3 months", "a year"
    var per: String {
        switch self {
        case .monthly: "a month"
        case .quarterly: "every 3 months"
        case .yearly: "a year"
        }
    }
}

/// A repeating charge the finder spotted.
struct DetectedSubscription: Identifiable, Hashable, Sendable {
    /// Stable while the charges stay: the merchant and its first charge in the window.
    var id: String { "\(merchantKey):\(charges.first?.id ?? "")" }
    let merchantKey: String
    let merchantName: String
    /// The newest raw name it was charged under.
    let rawMerchant: String
    let cadence: SubscriptionCadence
    /// Oldest first.
    let charges: [SubscriptionCharge]
    /// The amount before the price changed, when it changed during these charges.
    let previousAmountCents: Int64?
    /// The first charge at the new price.
    let priceChangedOn: Date?

    var amountCents: Int64 { charges.last?.amountCents ?? 0 }
    var lastDate: Date { charges.last?.date ?? .distantPast }
    var yearlyCents: Int64 { amountCents * cadence.perYear }
    var amounts: Set<Int64> { Set(charges.map(\.amountCents)) }

    /// When the next charge should come.
    func nextDate(calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: cadence.months, to: lastDate) ?? lastDate
    }

    /// How much more each charge costs since the price went up, or nil.
    var priceIncreaseCents: Int64? {
        guard let previousAmountCents, amountCents > previousAmountCents else { return nil }
        return amountCents - previousAmountCents
    }

    /// The price went up within the last 45 days (it's news, not history).
    func hasRecentIncrease(now: Date = .now) -> Bool {
        guard priceIncreaseCents != nil, let priceChangedOn else { return false }
        return now.timeIntervalSince(priceChangedOn) <= 45 * 86_400
    }
}

enum SubscriptionDetector {
    /// How far back to look: long enough to see a yearly charge twice.
    static let lookbackDays = 420
    /// Two charges "match" when they're within this fraction of each other.
    static let sameAmountTolerance = 0.02
    /// One price change (up or down) of at most this fraction is allowed in a run.
    static let priceChangeLimit = 0.35
    /// At most this many subscriptions per merchant (several apps billed by one store).
    static let maximumPerMerchant = 6

    static func detect(_ charges: [SubscriptionCharge], now: Date = .now,
                       calendar: Calendar = .current) -> [DetectedSubscription] {
        let earliest = calendar.date(byAdding: .day, value: -lookbackDays, to: now) ?? now
        let recent = charges.filter { $0.amountCents > 0 && $0.date >= earliest && $0.date <= now && !$0.merchantKey.isEmpty }
        let groups = Dictionary(grouping: recent, by: \.merchantKey)
        var found: [DetectedSubscription] = []
        for (_, group) in groups {
            found += detectInMerchant(group.sorted { ($0.date, $0.id) < ($1.date, $1.id) }, now: now, calendar: calendar)
        }
        return found.sorted {
            ($0.yearlyCents, $1.merchantName.lowercased()) > ($1.yearlyCents, $0.merchantName.lowercased())
        }
    }

    /// Subscriptions in one merchant's charges (sorted oldest first).
    static func detectInMerchant(_ charges: [SubscriptionCharge], now: Date,
                                 calendar: Calendar) -> [DetectedSubscription] {
        var remaining = charges
        var found: [DetectedSubscription] = []
        while found.count < maximumPerMerchant, let next = bestRun(in: remaining, now: now, calendar: calendar) {
            found.append(next)
            let used = Set(next.charges.map(\.id))
            remaining.removeAll { used.contains($0.id) }
        }
        return found
    }

    /// The longest current run of charges at one cadence, or nil.
    private static func bestRun(in charges: [SubscriptionCharge], now: Date, calendar: Calendar) -> DetectedSubscription? {
        guard charges.count >= 2 else { return nil }
        var best: (run: [Int], cadence: SubscriptionCadence)?
        for cadence in SubscriptionCadence.allCases {
            // Loose amounts first; if the merchant has other charges in between (a store you
            // also shop at), insist on the exact same amount so ordinary purchases don't
            // line up into a fake subscription.
            guard var run = longestRun(charges, cadence: cadence, exact: false, now: now, calendar: calendar) else { continue }
            if noise(run, in: charges) > 0 {
                guard let exact = longestRun(charges, cadence: cadence, exact: true, now: now, calendar: calendar) else { continue }
                run = exact
                // The same price charged again outside the run (coffee, a regular order)
                // is a habit, not a subscription.
                if sameAmountNoise(run, in: charges) > 1 { continue }
            }
            // Prefer more charges; on a tie, the shorter cadence.
            if run.count > (best?.run.count ?? 0) { best = (run, cadence) }
        }
        guard let best else { return nil }
        let picked = best.run.map { charges[$0] }
        var previous: Int64?
        var changedOn: Date?
        for (a, b) in zip(picked, picked.dropFirst()) where relation(a.amountCents, b.amountCents, exact: false) != .same {
            previous = a.amountCents
            changedOn = b.date
        }
        return DetectedSubscription(merchantKey: picked[0].merchantKey,
                                    merchantName: picked.last?.merchantName ?? picked[0].merchantName,
                                    rawMerchant: picked.last?.rawMerchant ?? picked[0].rawMerchant,
                                    cadence: best.cadence, charges: picked,
                                    previousAmountCents: previous, priceChangedOn: changedOn)
    }

    enum AmountRelation { case same, step, different }

    static func relation(_ a: Int64, _ b: Int64, exact: Bool) -> AmountRelation {
        if a == b { return .same }
        let low = Double(min(a, b)), high = Double(max(a, b))
        guard low > 0 else { return .different }
        let change = (high - low) / low
        if !exact && change <= sameAmountTolerance { return .same }
        return change <= priceChangeLimit ? .step : .different
    }

    /// Indices of the longest run (each charge one cadence after the last, the same amount
    /// apart from at most one price change) that's still going. nil if none is long enough.
    private static func longestRun(_ charges: [SubscriptionCharge], cadence: SubscriptionCadence, exact: Bool,
                                   now: Date, calendar: Calendar) -> [Int]? {
        let n = charges.count
        let days = charges.map { calendar.startOfDay(for: $0.date) }
        // length[j][s]: longest run ending at j having used s price changes (0 = none yet).
        var length = Array(repeating: [1, 0], count: n)
        var previous = Array(repeating: [(-1, -1), (-1, -1)], count: n)
        for j in 0..<n {
            for i in 0..<j {
                let gap = calendar.dateComponents([.day], from: days[i], to: days[j]).day ?? 0
                guard cadence.gapRange.contains(gap) else { continue }
                let r = relation(charges[i].amountCents, charges[j].amountCents, exact: exact)
                for s in 0...1 where length[i][s] > 0 {
                    let ns: Int
                    switch r {
                    case .same: ns = s
                    case .step where s == 0: ns = 1
                    default: continue
                    }
                    if length[i][s] + 1 > length[j][ns] {
                        length[j][ns] = length[i][s] + 1
                        previous[j][ns] = (i, s)
                    }
                }
            }
        }
        var end: (index: Int, steps: Int, length: Int)?
        for j in 0..<n {
            let since = calendar.dateComponents([.day], from: days[j], to: calendar.startOfDay(for: now)).day ?? .max
            guard since <= cadence.staleAfterDays else { continue }
            // A price change doesn't count toward the charges needed: two yearly charges
            // a year apart only count when they're the same price.
            for s in 0...1 where length[j][s] > 0 && length[j][s] - s >= cadence.minimumCharges {
                let counted = length[j][s] - s
                // Most charges first; on a tie, the one that ends later.
                if counted > (end?.length ?? 0) || (counted == end?.length && j > end!.index) {
                    end = (j, s, counted)
                }
            }
        }
        guard let end else { return nil }
        var run: [Int] = []
        var cursor = (end.index, end.steps)
        while cursor.0 >= 0 {
            run.append(cursor.0)
            cursor = previous[cursor.0][cursor.1]
        }
        return run.reversed()
    }

    /// Other charges from the merchant between the run's first and last charge.
    private static func noise(_ run: [Int], in charges: [SubscriptionCharge]) -> Int {
        guard let first = run.first, let last = run.last else { return 0 }
        let inRun = Set(run)
        return (first...last).filter { !inRun.contains($0) }.count
    }

    /// Other charges from the merchant in the run's span at one of the run's exact prices.
    private static func sameAmountNoise(_ run: [Int], in charges: [SubscriptionCharge]) -> Int {
        guard let first = run.first, let last = run.last else { return 0 }
        let inRun = Set(run)
        let amounts = Set(run.map { charges[$0].amountCents })
        return (first...last).filter { !inRun.contains($0) && amounts.contains(charges[$0].amountCents) }.count
    }
}

// MARK: - In the budget

/// A subscription as the Subscriptions screen shows it.
struct FoundSubscription: Identifiable, Hashable {
    enum Status: Hashable {
        /// Spotted, not looked at yet.
        case new
        /// You said it's a subscription (and Two Cents watches its price).
        case confirmed
        /// You said to leave it out.
        case ignored
        /// It's one of your recurring bills.
        case bill
    }

    var id: String { detected.id }
    let detected: DetectedSubscription
    let status: Status
    /// The recurring bill it matches, if any.
    let billID: NSManagedObjectID?
    /// The bill's amount, when it isn't the latest charge (the price changed).
    let billAmountCents: Int64?

    var isTracked: Bool { status == .confirmed || status == .bill }
}

@MainActor
enum SubscriptionFinder {
    nonisolated static let rulePrefix = "subscription."

    // MARK: Reading

    /// Every subscription in the budget, newest decisions applied.
    static func subscriptions(in household: Household, now: Date = .now) -> [FoundSubscription] {
        let detected = SubscriptionDetector.detect(charges(in: household, now: now), now: now)
        let decisions = self.decisions(in: household)
        let bills = ((household.recurringBills as? Set<RecurringBill>) ?? []).filter { !$0.isDeleted }

        let decisionFor = assign(decisions.map { ($0.key, $0.amount, $0) }, to: detected)
        let billFor = assign(bills.compactMap { bill -> (String, Int64, RecurringBill)? in
            let key = billMerchantKey(bill, in: household)
            return key.isEmpty ? nil : (key, bill.amountCents, bill)
        }, to: detected)

        return detected.map { sub in
            let bill = billFor[sub.id]
            let status: FoundSubscription.Status
            if bill != nil { status = .bill } else {
                switch decisionFor[sub.id]?.state {
                case .confirmed: status = .confirmed
                case .ignored: status = .ignored
                case nil: status = .new
                }
            }
            return FoundSubscription(detected: sub, status: status, billID: bill?.objectID,
                                     billAmountCents: bill.map(\.amountCents).flatMap { $0 == sub.amountCents ? nil : $0 })
        }
    }

    /// Spending in the look-back window: no refunds, recurring bills Two Cents added itself,
    /// or expenses left out of the budget. Parts of a split purchase count as one charge.
    static func charges(in household: Household, now: Date = .now) -> [SubscriptionCharge] {
        let context = household.managedObjectContext ?? BudgetStore.context
        let earliest = Calendar.current.date(byAdding: .day, value: -SubscriptionDetector.lookbackDays, to: now) ?? now
        let request = Expense.request()
        request.predicate = NSPredicate(
            format: "household == %@ AND date >= %@ AND amountCents > 0 AND merchant != nil AND merchant != '' AND excludeFromBudget == NO AND (source == nil OR source != %@)",
            household, earliest as NSDate, ExpenseSource.recurring.rawValue)
        let expenses = (try? context.fetch(request)) ?? []
        var splits: [UUID: [Expense]] = [:]
        var charges: [SubscriptionCharge] = []
        for expense in expenses {
            if let group = expense.splitGroupID { splits[group, default: []].append(expense); continue }
            if let charge = charge(for: [expense], in: household) { charges.append(charge) }
        }
        for parts in splits.values {
            if let charge = charge(for: parts, in: household) { charges.append(charge) }
        }
        return charges
    }

    private static func charge(for parts: [Expense], in household: Household) -> SubscriptionCharge? {
        guard let first = parts.first, let raw = first.merchant?.nilIfEmpty, let date = first.date else { return nil }
        let name = MerchantNames.displayName(for: raw, in: household)
        return SubscriptionCharge(id: (first.splitGroupID ?? first.id)?.uuidString ?? first.objectID.uriRepresentation().absoluteString,
                                  merchantKey: MerchantNames.groupKey(name), merchantName: name, rawMerchant: raw,
                                  amountCents: parts.reduce(0) { $0 + $1.amountCents }, date: date)
    }

    private static func billMerchantKey(_ bill: RecurringBill, in household: Household) -> String {
        MerchantNames.groupKey(MerchantNames.displayName(for: bill.merchant?.nilIfEmpty ?? bill.displayName, in: household))
    }

    /// Matches each item (a decision or a bill: merchant key and amount) to the subscription
    /// from the same merchant it belongs to: one charged that amount, else the closest price.
    private static func assign<T>(_ items: [(String, Int64, T)], to subs: [DetectedSubscription]) -> [String: T] {
        let byMerchant = Dictionary(grouping: subs, by: \.merchantKey)
        var result: [String: T] = [:]
        for (key, amount, item) in items {
            guard let candidates = byMerchant[key], !candidates.isEmpty else { continue }
            func distance(_ sub: DetectedSubscription) -> Double {
                if sub.amounts.contains(amount) { return 0 }
                return sub.amounts.map { abs(Double($0 - amount)) / Double(max($0, 1)) }.min() ?? .infinity
            }
            if let match = candidates.min(by: { distance($0) < distance($1) }), result[match.id] == nil {
                result[match.id] = item
            }
        }
        return result
    }

    // MARK: Decisions

    enum Decision: String { case confirmed, ignored }

    struct StoredDecision {
        let state: Decision
        let key: String
        let amount: Int64
        let rule: MerchantRule
    }

    /// "subscription.<state>:<merchant key>:<cents>"
    nonisolated static func ruleKey(_ state: Decision, merchantKey: String, amountCents: Int64) -> String {
        "\(rulePrefix)\(state.rawValue):\(merchantKey):\(amountCents)"
    }

    nonisolated static func parse(_ ruleKey: String) -> (state: Decision, key: String, amount: Int64)? {
        guard ruleKey.hasPrefix(rulePrefix) else { return nil }
        let parts = ruleKey.dropFirst(rulePrefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, let state = Decision(rawValue: String(parts[0])),
              !parts[1].isEmpty, let amount = Int64(parts[2]) else { return nil }
        return (state, String(parts[1]), amount)
    }

    /// Whether a merchant rule is one of these hidden decisions (reset tools leave them alone).
    nonisolated static func isDecisionKey(_ key: String?) -> Bool { key?.hasPrefix(rulePrefix) == true }

    static func decisions(in household: Household) -> [StoredDecision] {
        ((household.merchantRules as? Set<MerchantRule>) ?? [])
            .filter { !$0.isDeleted }
            .sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            .compactMap { rule in
                guard let parsed = parse(rule.merchantKey ?? "") else { return nil }
                return StoredDecision(state: parsed.state, key: parsed.key, amount: parsed.amount, rule: rule)
            }
    }

    /// Remembers that this is (or isn't) a subscription, for both of you.
    static func mark(_ sub: DetectedSubscription, as state: Decision, in household: Household) throws {
        let context = household.managedObjectContext ?? BudgetStore.context
        removeDecisions(for: sub, in: household, context: context)
        let rule = BudgetStore.insert(MerchantRule.self, near: household, in: context)
        rule.id = UUID()
        rule.merchantKey = ruleKey(state, merchantKey: sub.merchantKey, amountCents: sub.amountCents)
        rule.household = household
        rule.updatedAt = .now
        try BudgetStore.save()
    }

    /// Forgets what you decided, so it shows as new again.
    static func clearDecision(for sub: DetectedSubscription, in household: Household) throws {
        removeDecisions(for: sub, in: household, context: household.managedObjectContext ?? BudgetStore.context)
        try BudgetStore.save()
    }

    private static func removeDecisions(for sub: DetectedSubscription, in household: Household,
                                        context: NSManagedObjectContext) {
        let siblings = SubscriptionDetector.detect(charges(in: household)).filter { $0.merchantKey == sub.merchantKey }
        for decision in decisions(in: household) where decision.key == sub.merchantKey {
            // With several subscriptions from one merchant, only touch this one's decision.
            let mine = sub.amounts.contains(decision.amount)
                || siblings.count <= 1
                || !siblings.contains { $0.id != sub.id && $0.amounts.contains(decision.amount) }
            if mine { context.delete(decision.rule) }
        }
    }

    // MARK: Recurring bills

    /// Adds the subscription to Recurring Bills at its current price, on the day it's
    /// charged. The bill keeps the statement's name, so imported charges for it are caught
    /// as duplicates, and it isn't added in a month that already has the charge.
    @discardableResult
    static func makeBill(from sub: DetectedSubscription, in household: Household) throws -> RecurringBill {
        let calendar = Calendar.current
        let category = BudgetStore.suggestedCategory(forMerchant: sub.rawMerchant, in: household)
            ?? latestCategory(for: sub, in: household)
        let bill = BudgetStore.insert(RecurringBill.self, near: household, in: BudgetStore.context)
        bill.id = UUID()
        bill.createdAt = .now
        bill.household = household
        RecurringBills.update(bill, name: sub.merchantName, merchant: sub.rawMerchant, amountCents: sub.amountCents,
                              dayOfMonth: calendar.component(.day, from: sub.lastDate), category: category,
                              spender: nil, isActive: true)
        bill.intervalMonths = Int16(sub.cadence.months)
        bill.anchorMonth = sub.cadence.months > 1 ? Int16(calendar.component(.month, from: sub.lastDate)) : 0
        // Keeps it a subscription if the bill is deleted later.
        try mark(sub, as: .confirmed, in: household)
        return bill
    }

    /// Sets the bill to the subscription's new price.
    static func updateBillAmount(_ found: FoundSubscription) throws {
        guard let id = found.billID, let bill = try? BudgetStore.context.existingObject(with: id) as? RecurringBill else { return }
        bill.amountCents = found.detected.amountCents
        try BudgetStore.save()
    }

    private static func latestCategory(for sub: DetectedSubscription, in household: Household) -> BudgetCategory? {
        let request = Expense.request()
        request.predicate = NSPredicate(format: "household == %@ AND merchant ==[c] %@ AND category != nil",
                                        household, sub.rawMerchant)
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
        request.fetchLimit = 1
        return (try? BudgetStore.context.fetch(request).first)?.category
    }
}

extension RecurringBills {
    /// The month already has this bill's charge from somewhere else (an import, or logged by
    /// hand): same merchant, within 10% of the amount. Then the bill isn't added again.
    static func isAlreadyCharged(_ bill: RecurringBill, month: Date = .now) -> Bool {
        guard let household = bill.household, let raw = bill.merchant?.nilIfEmpty, bill.amountCents > 0 else { return false }
        let key = MerchantNames.groupKey(MerchantNames.displayName(for: raw, in: household))
        let interval = BudgetStore.monthInterval(for: month)
        let request = Expense.request()
        request.predicate = NSPredicate(
            format: "household == %@ AND date >= %@ AND date < %@ AND amountCents > 0 AND merchant != nil AND (source == nil OR source != %@)",
            household, interval.start as NSDate, interval.end as NSDate, ExpenseSource.recurring.rawValue)
        let low = Double(bill.amountCents) * 0.9, high = Double(bill.amountCents) * 1.1
        return ((try? BudgetStore.context.fetch(request)) ?? []).contains { expense in
            let amount = Double(expense.amountCents)
            guard amount >= low, amount <= high, let merchant = expense.merchant else { return false }
            return MerchantNames.groupKey(MerchantNames.displayName(for: merchant, in: household)) == key
        }
    }
}
