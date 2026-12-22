import XCTest
@testable import Two_Cents

final class TabOrderTests: XCTestCase {
    private enum Item: String, CaseIterable { case a, b, c, d, e }

    func testEmptyGivesUsualOrder() {
        XCTAssertEqual(TabOrder.ordered("", as: Item.self), Item.allCases)
    }

    func testRoundTrips() {
        let order: [Item] = [.c, .a, .e, .b, .d]
        XCTAssertEqual(TabOrder.ordered(TabOrder.encode(order), as: Item.self), order)
    }

    func testNewTabsComeAfterSavedOnesAndUnknownNamesAreSkipped() {
        XCTAssertEqual(TabOrder.ordered("d,gone,b,d", as: Item.self), [.d, .b, .a, .c, .e])
    }

    func testMoveDown() {
        // Drag "a" below "c": List reports destination 3.
        let all = Item.allCases
        XCTAssertEqual(TabOrder.move(all, visible: all, fromOffsets: [0], toOffset: 3), [.b, .c, .a, .d, .e])
    }

    func testMoveUp() {
        let all = Item.allCases
        XCTAssertEqual(TabOrder.move(all, visible: all, fromOffsets: [4], toOffset: 0), [.e, .a, .b, .c, .d])
    }

    func testHiddenTabsKeepTheirPlaces() {
        // "b" and "d" are hidden (feature off). Move "e" to the top of what's on screen.
        let order = Item.allCases
        let visible: [Item] = [.a, .c, .e]
        XCTAssertEqual(TabOrder.move(order, visible: visible, fromOffsets: [2], toOffset: 0), [.e, .b, .a, .d, .c])
    }
}
