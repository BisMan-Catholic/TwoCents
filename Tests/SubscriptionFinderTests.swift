import XCTest
import CoreData
@testable import Two_Cents

/// Subscription finder: spotting repeating charges and price increases, and keeping what
/// you decided. Every merchant and amount here is made up.
final class SubscriptionFinderTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private var now: Date { date(2026, 12, 15) }

    private func charge(_ merchant: String, _ cents: Int64, _ date: Date, id: String? = nil) -> SubscriptionCharge {
        SubscriptionCharge(id: id ?? UUID().uuidString, merchantKey: MerchantNames.groupKey(merchant),
                           merchantName: merchant, rawMerchant: merchant.uppercased(), amountCents: cents, date: date)
    }

    /// One charge a month, ending in `last`, oldest first.
    private func monthly(_ merchant: String, _ amounts: [Int64], last: Date) -> [SubscriptionCharge] {
        amounts.enumerated().map { index, cents in
            charge(merchant, cents, calendar.date(byAdding: .month, value: index - (amounts.count - 1), to: last)!)
        }
    }

    private func detect(_ charges: [SubscriptionCharge]) -> [DetectedSubscription] {
        SubscriptionDetector.detect(charges, now: now, calendar: calendar)
    }

    func testFindsAMonthlyChargeAndItsYearlyCost() throws {
        let found = detect(monthly("Example Streaming", Array(repeating: 1299, count: 6), last: date(2026, 12, 3)))
        let sub = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(sub.cadence, .monthly)
        XCTAssertEqual(sub.amountCents, 1299)
        XCTAssertEqual(sub.yearlyCents, 15_588)
        XCTAssertEqual(sub.charges.count, 6)
        XCTAssertNil(sub.priceIncreaseCents)
        XCTAssertEqual(calendar.component(.month, from: sub.nextDate(calendar: calendar)), 1)
    }

    func testTwoChargesAreNotEnoughForMonthly() {
        XCTAssertTrue(detect(monthly("Example Streaming", [1299, 1299], last: date(2026, 12, 3))).isEmpty)
    }

    func testBillingDatesThatDriftWithMonthLengthsStillCount() throws {
        let charges = [charge("Sample Gym", 3500, date(2026, 8, 31)), charge("Sample Gym", 3500, date(2026, 9, 30)),
                       charge("Sample Gym", 3500, date(2026, 10, 31)), charge("Sample Gym", 3500, date(2026, 11, 28))]
        let sub = try XCTUnwrap(detect(charges).first)
        XCTAssertEqual(sub.cadence, .monthly)
        XCTAssertEqual(sub.charges.count, 4)
    }

    func testFlagsAPriceIncrease() throws {
        let charges = monthly("Example Streaming", [1549, 1549, 1549, 1549, 1799, 1799], last: date(2026, 12, 3))
        let sub = try XCTUnwrap(detect(charges).first)
        XCTAssertEqual(sub.amountCents, 1799)
        XCTAssertEqual(sub.previousAmountCents, 1549)
        XCTAssertEqual(sub.priceIncreaseCents, 250)
        XCTAssertEqual(sub.priceChangedOn, charges[4].date)
        XCTAssertTrue(sub.hasRecentIncrease(now: now), "The increase was in November, within 45 days")
        XCTAssertFalse(sub.hasRecentIncrease(now: date(2027, 3, 1)), "Old news by spring")
    }

    func testAPriceDecreaseIsNotAnIncrease() throws {
        let sub = try XCTUnwrap(detect(monthly("Example Music", [1099, 1099, 999, 999], last: date(2026, 12, 3))).first)
        XCTAssertEqual(sub.amountCents, 999)
        XCTAssertNil(sub.priceIncreaseCents)
        XCTAssertFalse(sub.hasRecentIncrease(now: now))
    }

    func testOrdinaryShoppingIsNotASubscription() {
        // A grocery run every week or so, different amounts every time.
        var charges: [SubscriptionCharge] = []
        var day = date(2026, 1, 4)
        var cents: Int64 = 4_200
        while day < now {
            charges.append(charge("Corner Market", cents, day))
            cents = 2_500 + (cents * 7 + 1_311) % 9_000
            day = calendar.date(byAdding: .day, value: 6 + Int(cents % 4), to: day)!
        }
        XCTAssertGreaterThan(charges.count, 40)
        XCTAssertTrue(detect(charges).isEmpty)
    }

    func testFindsASubscriptionAmongOtherPurchasesAtTheSameStore() throws {
        var charges = monthly("Online Store", Array(repeating: 1499, count: 8), last: date(2026, 12, 9))
        let others: [(Int, Int, Int64)] = [(5, 2, 2_399), (5, 20, 1_250), (6, 11, 4_590), (7, 3, 1_520), (7, 29, 899),
                                           (8, 14, 6_720), (9, 9, 1_480), (10, 1, 3_315), (10, 27, 2_049), (11, 18, 1_510)]
        charges += others.map { charge("Online Store", $0.2, date(2026, $0.0, $0.1)) }
        let found = detect(charges)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.amountCents, 1499)
        XCTAssertEqual(found.first?.charges.count, 8)
    }

    func testSeveralSubscriptionsFromOneMerchant() {
        let charges = monthly("App Marketplace", Array(repeating: 299, count: 5), last: date(2026, 12, 1))
            + monthly("App Marketplace", Array(repeating: 1099, count: 5), last: date(2026, 12, 7))
        let found = detect(charges)
        XCTAssertEqual(Set(found.map(\.amountCents)), [299, 1099])
        XCTAssertEqual(Set(found.map(\.id)).count, 2)
    }

    func testACancelledSubscriptionIsLeftOut() {
        XCTAssertTrue(detect(monthly("Old Magazine", Array(repeating: 599, count: 6), last: date(2026, 9, 1))).isEmpty)
    }

    func testFindsYearlyAndQuarterlyCharges() throws {
        let yearly = [charge("Sample Cloud Backup", 9_999, date(2025, 11, 20)), charge("Sample Cloud Backup", 9_999, date(2026, 11, 20))]
        let quarterly = [charge("Sample Water Filters", 4_500, date(2026, 3, 10)), charge("Sample Water Filters", 4_500, date(2026, 6, 9)),
                         charge("Sample Water Filters", 4_500, date(2026, 9, 8)), charge("Sample Water Filters", 4_500, date(2026, 12, 7))]
        let found = detect(yearly + quarterly)
        let year = try XCTUnwrap(found.first { $0.merchantName == "Sample Cloud Backup" })
        XCTAssertEqual(year.cadence, .yearly)
        XCTAssertEqual(year.yearlyCents, 9_999)
        let quarter = try XCTUnwrap(found.first { $0.merchantName == "Sample Water Filters" })
        XCTAssertEqual(quarter.cadence, .quarterly)
        XCTAssertEqual(quarter.yearlyCents, 18_000)
        XCTAssertEqual(found.first?.merchantName, "Sample Water Filters", "Most expensive a year first")
    }

    @MainActor
    func testRuleKeysRoundTrip() throws {
        let key = SubscriptionFinder.ruleKey(.ignored, merchantKey: "examplestreaming", amountCents: 1799)
        XCTAssertTrue(SubscriptionFinder.isDecisionKey(key))
        XCTAssertFalse(SubscriptionFinder.isDecisionKey(BudgetStore.merchantKey(key)), "Real merchant keys never look like one")
        let parsed = try XCTUnwrap(SubscriptionFinder.parse(key))
        XCTAssertEqual(parsed.state, .ignored)
        XCTAssertEqual(parsed.key, "examplestreaming")
        XCTAssertEqual(parsed.amount, 1799)
        XCTAssertNil(SubscriptionFinder.parse("subscription.maybe:x:1"))
        XCTAssertNil(SubscriptionFinder.parse("examplestreaming"))
    }

    // MARK: In the budget

    @MainActor
    func testDecisionsAndBillsSetEachSubscriptionsStatus() throws {
        let container = NSPersistentContainer(name: "Subscriptions", managedObjectModel: BudgetModel.shared)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        let context = container.viewContext

        let household = Household(context: context)
        household.id = UUID()
        let today = Date.now
        func add(_ merchant: String, _ cents: Int64, monthsAgo: Int, source: ExpenseSource = .imported) {
            let expense = Expense(context: context)
            expense.id = UUID()
            expense.merchant = merchant
            expense.amountCents = cents
            expense.date = Calendar.current.date(byAdding: .month, value: -monthsAgo, to: today)
            expense.source = source.rawValue
            expense.household = household
        }
        for months in 0..<5 {
            add("EXAMPLE STREAMING", months < 2 ? 1799 : 1549, monthsAgo: months)
            add("SAMPLE NEWS", 899, monthsAgo: months)
            add("SAMPLE GYM", 3500, monthsAgo: months)
            add("SAMPLE PHONE", 6000, monthsAgo: months)
            add("SAMPLE PHONE", 6000, monthsAgo: months, source: .recurring) // posted by the bill: ignored
        }
        // You said the old price was a subscription before it went up.
        let confirm = MerchantRule(context: context)
        confirm.id = UUID()
        confirm.merchantKey = SubscriptionFinder.ruleKey(.confirmed, merchantKey: MerchantNames.groupKey("Example Streaming"), amountCents: 1549)
        confirm.household = household
        let ignore = MerchantRule(context: context)
        ignore.id = UUID()
        ignore.merchantKey = SubscriptionFinder.ruleKey(.ignored, merchantKey: MerchantNames.groupKey("Sample News"), amountCents: 899)
        ignore.household = household
        let bill = RecurringBill(context: context)
        bill.id = UUID()
        bill.name = "Phone"
        bill.merchant = "SAMPLE PHONE"
        bill.amountCents = 5500
        bill.household = household
        try context.save()
        MerchantNames.invalidate()

        let found = SubscriptionFinder.subscriptions(in: household)
        func status(_ name: String) -> FoundSubscription? { found.first { $0.detected.merchantName == name } }
        XCTAssertEqual(found.count, 4)
        XCTAssertEqual(status("Example Streaming")?.status, .confirmed)
        XCTAssertEqual(status("Example Streaming")?.detected.priceIncreaseCents, 250)
        XCTAssertEqual(status("Sample News")?.status, .ignored)
        XCTAssertEqual(status("Sample Gym")?.status, .new)
        XCTAssertEqual(status("Sample Phone")?.status, .bill)
        XCTAssertEqual(status("Sample Phone")?.billAmountCents, 5500, "The bill is behind the charged price")
        XCTAssertEqual(status("Sample Phone")?.detected.charges.count, 5, "The bill's own expenses don't count")
    }
}
