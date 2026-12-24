import XCTest
@testable import Two_Cents

final class ExpenseMessageTests: XCTestCase {
    private let content = ExpenseMessageContent(
        emoji: "🛒", amountCents: 10_50, categoryName: "Groceries", merchant: "Corner Market",
        note: "Snacks", spender: "Sam", day: nil,
        categoryRemainingCents: -66_00, overallRemainingCents: 466_00)

    private var amount: String { Money.format(10_50) }

    func testUsualMessageIsUnchanged() {
        let text = ExpenseMessage.text(for: content, parts: ExpenseMessagePart.defaultParts)
        XCTAssertEqual(text, """
        🛒 \(amount) · Groceries
        Corner Market · Sam
        \(Money.format(66_00, showCents: false)) over in Groceries · \(Money.format(466_00, showCents: false)) left overall
        """)
    }

    func testNoteIsOffByDefault() {
        XCTAssertFalse(ExpenseMessagePart.defaultParts.contains(.note))
        XCTAssertTrue(ExpenseMessage.text(for: content, parts: Set(ExpenseMessagePart.allCases)).contains("Snacks"))
    }

    func testLeavesOutPartsTurnedOff() {
        let text = ExpenseMessage.text(for: content, parts: [.amount, .merchant, .overallLeft])
        XCTAssertEqual(text, "\(amount)\nCorner Market\n\(Money.format(466_00, showCents: false)) left overall")
    }

    func testEmojiAloneOnFirstLine() {
        XCTAssertEqual(ExpenseMessage.text(for: content, parts: [.emoji, .spender]), "🛒\nSam")
    }

    func testEverythingOffStillSendsTheAmount() {
        XCTAssertEqual(ExpenseMessage.text(for: content, parts: []), amount)
        XCTAssertEqual(ExpenseMessage.text(for: content, parts: [.note]), "Snacks")
    }

    func testNotCountedOnlyWithALeftPart() {
        var excluded = content
        excluded.excludedFromBudget = true
        excluded.categoryRemainingCents = nil
        excluded.overallRemainingCents = nil
        XCTAssertTrue(ExpenseMessage.text(for: excluded, parts: ExpenseMessagePart.defaultParts)
            .hasSuffix("Not counted in the budget"))
        XCTAssertFalse(ExpenseMessage.text(for: excluded, parts: [.amount, .category])
            .contains("Not counted"))
    }

    func testChoicesAreSavedPerPart() {
        let defaults = UserDefaults(suiteName: "ExpenseMessageTests")!
        defaults.removePersistentDomain(forName: "ExpenseMessageTests")
        XCTAssertEqual(ExpenseMessagePart.included(in: defaults), ExpenseMessagePart.defaultParts)
        ExpenseMessagePart.setIncluded(.overallLeft, false, in: defaults)
        ExpenseMessagePart.setIncluded(.note, true, in: defaults)
        let included = ExpenseMessagePart.included(in: defaults)
        XCTAssertFalse(included.contains(.overallLeft))
        XCTAssertTrue(included.contains(.note))
        defaults.removePersistentDomain(forName: "ExpenseMessageTests")
    }
}
