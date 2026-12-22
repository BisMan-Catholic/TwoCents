import XCTest
@testable import Two_Cents

/// The Reports screen's periods: which days each covers, how the chart is split, the
/// average and what the arrows compare. Dates and amounts are made up.
final class ReportPeriodTests: XCTestCase {
    /// A fixed calendar so the tests don't depend on the machine's region: weeks start
    /// on Sunday, everything in UTC.
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func interval(_ period: ReportPeriod, _ at: Date) -> DateInterval {
        period.interval(containing: at, calendar: calendar)
    }

    // MARK: Intervals

    func testEachPeriodCoversTheRightDays() {
        let tuesday = date(2026, 12, 22, hour: 15)
        XCTAssertEqual(interval(.day, tuesday), DateInterval(start: date(2026, 12, 22), end: date(2026, 12, 23)))
        XCTAssertEqual(interval(.week, tuesday), DateInterval(start: date(2026, 12, 20), end: date(2026, 12, 27)),
                       "Sunday to Sunday with this calendar")
        XCTAssertEqual(interval(.month, tuesday), DateInterval(start: date(2026, 12, 1), end: date(2027, 1, 1)))
        XCTAssertEqual(interval(.quarter, tuesday), DateInterval(start: date(2026, 10, 1), end: date(2027, 1, 1)))
        XCTAssertEqual(interval(.halfYear, tuesday), DateInterval(start: date(2026, 7, 1), end: date(2027, 1, 1)))
        XCTAssertEqual(interval(.year, tuesday), DateInterval(start: date(2026, 1, 1), end: date(2027, 1, 1)))
    }

    func testQuartersAndHalvesStartOnTheRightMonth() {
        XCTAssertEqual(interval(.quarter, date(2026, 2, 3)).start, date(2026, 1, 1))
        XCTAssertEqual(interval(.quarter, date(2026, 4, 1)).start, date(2026, 4, 1))
        XCTAssertEqual(interval(.quarter, date(2026, 9, 30)), DateInterval(start: date(2026, 7, 1), end: date(2026, 10, 1)))
        XCTAssertEqual(interval(.halfYear, date(2026, 6, 30)), DateInterval(start: date(2026, 1, 1), end: date(2026, 7, 1)))
        XCTAssertEqual(interval(.halfYear, date(2026, 7, 1)).start, date(2026, 7, 1))
    }

    // MARK: Moving

    func testPreviousAndNextMoveByOnePeriod() {
        let now = date(2026, 12, 22, hour: 15)
        XCTAssertEqual(ReportPeriod.year.moving(now, by: -1, now: now, calendar: calendar), date(2025, 12, 22, hour: 15))
        XCTAssertEqual(ReportPeriod.week.moving(now, by: -1, now: now, calendar: calendar), date(2026, 12, 15, hour: 15))
        XCTAssertEqual(ReportPeriod.quarter.moving(now, by: -1, now: now, calendar: calendar), date(2026, 9, 22, hour: 15))
        XCTAssertEqual(ReportPeriod.halfYear.moving(now, by: -2, now: now, calendar: calendar), date(2025, 12, 22, hour: 15))
    }

    func testComingBackToTheCurrentPeriodSnapsToToday() {
        let now = date(2026, 12, 22, hour: 15)
        // From November 1, Next lands in December, which holds today.
        XCTAssertEqual(ReportPeriod.month.moving(date(2026, 11, 1), by: 1, now: now, calendar: calendar), now)
        // A short month doesn't skip one: January 31 goes to February.
        let february = ReportPeriod.month.moving(date(2026, 1, 31), by: 1, now: now, calendar: calendar)
        XCTAssertEqual(interval(.month, february).start, date(2026, 2, 1))
    }

    func testNextStopsAtThePeriodThatHoldsToday() {
        let now = date(2026, 12, 22, hour: 15)
        XCTAssertFalse(ReportPeriod.month.hasNext(after: interval(.month, now), now: now))
        XCTAssertTrue(ReportPeriod.month.hasNext(after: interval(.month, date(2026, 11, 5)), now: now))
        XCTAssertFalse(ReportPeriod.day.hasNext(after: interval(.day, now), now: now))
        XCTAssertTrue(ReportPeriod.day.hasNext(after: interval(.day, date(2026, 12, 21)), now: now))
    }

    // MARK: Chart bars

    func testBarsSplitEachPeriod() {
        let now = date(2026, 12, 22)
        XCTAssertTrue(ReportPeriod.day.bucketStarts(in: interval(.day, now), calendar: calendar).isEmpty, "A day has no chart")
        XCTAssertEqual(ReportPeriod.week.bucketStarts(in: interval(.week, now), calendar: calendar).count, 7)
        XCTAssertEqual(ReportPeriod.month.bucketStarts(in: interval(.month, date(2026, 2, 10)), calendar: calendar).count, 28)
        XCTAssertEqual(ReportPeriod.halfYear.bucketStarts(in: interval(.halfYear, now), calendar: calendar).count, 6)
        let months = ReportPeriod.year.bucketStarts(in: interval(.year, now), calendar: calendar)
        XCTAssertEqual(months.count, 12)
        XCTAssertEqual(months.first, date(2026, 1, 1))
        XCTAssertEqual(months.last, date(2026, 12, 1))
    }

    func testQuarterBarsAreTheWeeksThatTouchIt() {
        let weeks = ReportPeriod.quarter.bucketStarts(in: interval(.quarter, date(2026, 11, 1)), calendar: calendar)
        // October 1, 2026 is a Thursday, so the first week starts Sunday, September 27;
        // the last starts Sunday, December 27 and runs into January.
        XCTAssertEqual(weeks.first, date(2026, 9, 27))
        XCTAssertEqual(weeks.last, date(2026, 12, 27))
        XCTAssertEqual(weeks.count, 14)
    }

    func testTotalsLandInTheirBarAndOutsideSpendingIsLeftOut() {
        let year = interval(.year, date(2026, 6, 1))
        let totals = ReportPeriod.year.bucketTotals([
            (date(2026, 1, 3, hour: 9), 12_50),
            (date(2026, 1, 31, hour: 23), 7_50),
            (date(2026, 3, 1), 40_00),
            (date(2025, 12, 31, hour: 23), 999_00),
            (date(2027, 1, 1), 999_00),
        ], in: year, calendar: calendar)
        XCTAssertEqual(totals.count, 12)
        XCTAssertEqual(totals[0].cents, 20_00)
        XCTAssertEqual(totals[1].cents, 0)
        XCTAssertEqual(totals[2].cents, 40_00)
        XCTAssertEqual(totals.reduce(0) { $0 + $1.cents }, 60_00)
    }

    func testQuarterTotalsCountOnlyDaysInTheQuarter() {
        let quarter = interval(.quarter, date(2026, 11, 1))
        let totals = ReportPeriod.quarter.bucketTotals([
            (date(2026, 9, 28), 50_00), // the first week's September days are in Q3
            (date(2026, 10, 2), 10_00),
        ], in: quarter, calendar: calendar)
        XCTAssertEqual(totals.first?.start, date(2026, 9, 27))
        XCTAssertEqual(totals.first?.cents, 10_00)
    }

    // MARK: Average

    func testAverageSkipsBarsBeforeAnySpendingAndBarsToCome() {
        let now = date(2026, 6, 15)
        let bars: [(start: Date, cents: Int64)] = (1...12).map { month in
            let cents: Int64 = switch month {
            case 3: 300_00
            case 4: 0      // a quiet month in between still counts
            case 5: 600_00
            case 6: 300_00
            default: 0
            }
            return (start: date(2026, month, 1), cents: cents)
        }
        // March through June: 1,200 over four months.
        XCTAssertEqual(ReportPeriod.average(of: bars, now: now), 300_00)
    }

    func testAverageOfNothingIsZero() {
        let bars: [(start: Date, cents: Int64)] = [(date(2026, 1, 1), 0), (date(2026, 2, 1), 0)]
        XCTAssertEqual(ReportPeriod.average(of: bars, now: date(2026, 3, 1)), 0)
        XCTAssertEqual(ReportPeriod.average(of: [], now: date(2026, 3, 1)), 0)
    }

    func testAFullYearAveragesOverTwelveMonths() {
        let bars: [(start: Date, cents: Int64)] = (1...12).map { (start: date(2025, $0, 1), cents: Int64($0) * 100_00) }
        XCTAssertEqual(ReportPeriod.average(of: bars, now: date(2026, 12, 22)), 650_00)
    }

    // MARK: Comparison

    func testAMonthUnderWayIsComparedDayForDay() {
        let now = date(2026, 12, 22, hour: 15)
        let comparison = ReportPeriod.month.comparison(for: interval(.month, now), now: now, calendar: calendar)
        XCTAssertTrue(comparison.isPartial)
        XCTAssertEqual(comparison.current, DateInterval(start: date(2026, 12, 1), end: date(2026, 12, 23)))
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2026, 11, 1), end: date(2026, 11, 23)))
    }

    func testAFinishedPeriodIsComparedWithAllOfTheOneBefore() {
        let now = date(2026, 12, 22, hour: 15)
        let comparison = ReportPeriod.quarter.comparison(for: interval(.quarter, date(2026, 8, 1)), now: now, calendar: calendar)
        XCTAssertFalse(comparison.isPartial)
        XCTAssertEqual(comparison.current, DateInterval(start: date(2026, 7, 1), end: date(2026, 10, 1)))
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2026, 4, 1), end: date(2026, 7, 1)))
    }

    func testTheShorterMonthBeforeIsNotOverrun() {
        let now = date(2026, 3, 30, hour: 8)
        let comparison = ReportPeriod.month.comparison(for: interval(.month, now), now: now, calendar: calendar)
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2026, 2, 1), end: date(2026, 3, 1)))
    }

    func testTheLastDayOfAPeriodComparesWholePeriods() {
        let now = date(2026, 12, 31, hour: 20)
        let comparison = ReportPeriod.year.comparison(for: interval(.year, now), now: now, calendar: calendar)
        XCTAssertFalse(comparison.isPartial)
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2025, 1, 1), end: date(2026, 1, 1)))
    }

    func testADayIsComparedWithTheWholeDayBefore() {
        let now = date(2026, 12, 22, hour: 9)
        let comparison = ReportPeriod.day.comparison(for: interval(.day, now), now: now, calendar: calendar)
        XCTAssertFalse(comparison.isPartial)
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2026, 12, 21), end: date(2026, 12, 22)))
    }

    func testAWeekComparesWithTheWeekBefore() {
        let now = date(2026, 12, 22, hour: 9)
        let comparison = ReportPeriod.week.comparison(for: interval(.week, now), now: now, calendar: calendar)
        XCTAssertTrue(comparison.isPartial)
        XCTAssertEqual(comparison.current, DateInterval(start: date(2026, 12, 20), end: date(2026, 12, 23)))
        XCTAssertEqual(comparison.previous, DateInterval(start: date(2026, 12, 13), end: date(2026, 12, 16)))
    }
}
