import XCTest
@testable import Two_Cents

/// Month-end review: what went over, what was left and where the leftover went.
/// All numbers and names here are made up.
final class MonthReviewTests: XCTestCase {
    private let groceries = UUID(), dining = UUID(), gas = UUID(), fun = UUID()
    private let november = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 1))!

    private func summary(income: Int64? = nil) -> MonthSummary {
        MonthSummary(month: november, householdName: "Sample Budget", categories: [
            CategorySummary(id: groceries, name: "Groceries", emoji: "🛒", limitCents: 800_00, spentCents: 650_00),
            CategorySummary(id: dining, name: "Dining Out", emoji: "🍔", limitCents: 200_00, spentCents: 260_00),
            CategorySummary(id: gas, name: "Gas", emoji: "⛽️", limitCents: 300_00, spentCents: 300_00),
            CategorySummary(id: fun, name: "Fun", emoji: "🎉", limitCents: 100_00, spentCents: 20_00, carryCents: 50_00),
        ], spentBySpender: [:], incomeCents: income)
    }

    func testOverAndLeftAreSortedBiggestFirst() {
        let review = MonthReview.make(summary: summary(), rolloverIDs: [], sweeps: [])
        XCTAssertEqual(review.over.map(\.name), ["Dining Out"])
        XCTAssertEqual(review.over.first?.cents, 60_00)
        XCTAssertEqual(review.left.map(\.name), ["Groceries", "Fun"], "Gas spent exactly its limit")
        XCTAssertEqual(review.left.last?.cents, 130_00, "Rolled-over money counts as left")
        XCTAssertEqual(review.budgetCents, 1_450_00)
        XCTAssertEqual(review.spentCents, 1_230_00)
    }

    func testLeftoverWithoutIncomeIsBudgetMinusSpending() {
        let review = MonthReview.make(summary: summary(), rolloverIDs: [], sweeps: [])
        XCTAssertFalse(review.leftoverIsFromIncome)
        XCTAssertEqual(review.leftoverCents, 220_00)
        XCTAssertEqual(review.uses, [MonthReview.Use(kind: .notMoved, cents: 220_00)])
    }

    func testLeftoverSplitsIntoGoalsRolloverAndTheRest() {
        let review = MonthReview.make(summary: summary(income: 2_000_00), rolloverIDs: [fun],
                                      sweeps: [("🏖️ Vacation", 300_00), ("🏖️ Vacation", 100_00), ("🚗 Car", 50_00)])
        XCTAssertTrue(review.leftoverIsFromIncome)
        XCTAssertEqual(review.leftoverCents, 770_00)
        XCTAssertEqual(review.uses, [
            MonthReview.Use(kind: .goal("🏖️ Vacation"), cents: 400_00),
            MonthReview.Use(kind: .goal("🚗 Car"), cents: 50_00),
            MonthReview.Use(kind: .rollover, cents: 130_00),
            MonthReview.Use(kind: .notMoved, cents: 190_00),
        ])
    }

    func testRolloverNeverCountsMoreThanWhatIsLeft() {
        let review = MonthReview.make(summary: summary(), rolloverIDs: [groceries, fun],
                                      sweeps: [("🏖️ Vacation", 200_00)])
        XCTAssertEqual(review.uses, [
            MonthReview.Use(kind: .goal("🏖️ Vacation"), cents: 200_00),
            MonthReview.Use(kind: .rollover, cents: 20_00),
        ])
    }

    func testOverspentMonthHasNoUses() {
        let review = MonthReview.make(summary: summary(income: 1_000_00), rolloverIDs: [fun], sweeps: [])
        XCTAssertEqual(review.leftoverCents, -230_00)
        XCTAssertTrue(review.uses.isEmpty)
        XCTAssertTrue(review.shareText(now: november).contains("more went out than came in"))
    }

    func testLinkRoundTripsTheMonth() {
        let review = MonthReview.make(summary: summary(), rolloverIDs: [], sweeps: [])
        XCTAssertEqual(review.url.absoluteString, "twocents://review?month=2026-11")
        XCTAssertEqual(MonthReview.month(from: review.url), november)
        XCTAssertNil(MonthReview.month(from: URL(string: "twocents://summary?amount=1")))
        XCTAssertNil(MonthReview.month(from: URL(string: "twocents://review?month=soon")))
    }

    func testShareTextNamesWhatWentOver() {
        let text = MonthReview.make(summary: summary(), rolloverIDs: [], sweeps: []).shareText(now: november)
        XCTAssertTrue(text.hasPrefix("Sample Budget: November review"))
        let sixty = Money.format(60_00, showCents: false), leftover = Money.format(220_00, showCents: false)
        XCTAssertTrue(text.contains("Went over: 🍔 Dining Out \(sixty)"))
        XCTAssertTrue(text.contains("Left over: \(leftover). Not moved anywhere: \(leftover)."))
    }
}
