import XCTest
import WhoopStore
import StrandAnalytics
@testable import StrandCore

/// `SimilarDaysRead` on a synthetic year: ordinary nights, plus a run of short, restless nights that all followed an
/// evening with alcohol. The night in question is one more of those.
final class SimilarDaysReadTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func day(_ i: Int) -> String {
        SimilarDaysRead.shift("2026-01-01", by: i, calendar: calendar)!
    }

    private func row(_ i: Int, sleep: Double, hr: Int, hrv: Double, charge: Double, restless: Bool = false) -> DailyMetric {
        DailyMetric(day: day(i), totalSleepMin: sleep, efficiency: nil, deepMin: sleep * (restless ? 0.10 : 0.18),
                    remMin: sleep * (restless ? 0.15 : 0.22), lightMin: nil, disturbances: restless ? 14 : 6,
                    restingHr: hr, avgHrv: hrv, recovery: charge, strain: nil, exerciseCount: nil,
                    skinTempDevC: restless ? 0.4 : 0.0, respRateBpm: restless ? 15.5 : 14.5)
    }

    func testANightFindsItsKindAndCountsTheEveningsBefore() throws {
        var rows: [DailyMetric] = []
        var journal: [JournalEntry] = []
        let restless = Set(stride(from: 20, to: 300, by: 25))   // twelve nights
        for i in 0..<320 {
            if restless.contains(i) {
                rows.append(row(i, sleep: 330 + Double(i % 7), hr: 62, hrv: 31, charge: 35, restless: true))
                journal.append(JournalEntry(day: day(i - 1), question: "Alcohol", answeredYes: true, notes: nil))
            } else {
                let a = Double((i * 37) % 101) / 100, b = Double((i * 53) % 97) / 96
                rows.append(row(i, sleep: 410 + 70 * a, hr: 50 + Int(5 * b), hrv: 50 + 20 * b, charge: 60 + 30 * a))
            }
        }
        rows.append(row(330, sleep: 333, hr: 62, hrv: 31, charge: 30, restless: true))
        let finding = try XCTUnwrap(SimilarDaysRead.nights(like: day(330), rows: rows, journal: journal, calendar: calendar))
        XCTAssertGreaterThanOrEqual(finding.nights.count, SimilarDays.minimumNeighbors)
        let restlessDays = Set(restless.map(day))
        XCTAssertTrue(finding.nights.allSatisfy { restlessDays.contains($0.day) }, "its neighbours are the restless nights")
        XCTAssertTrue(finding.nights.allSatisfy { $0.eveningBefore == ["Alcohol"] })
        XCTAssertEqual(finding.eveningBefore.first?.label, "Alcohol")
        XCTAssertEqual(finding.eveningBefore.first?.count, finding.journalNights)
        XCTAssertEqual(finding.chargeAfter?.mean ?? 0, 35, accuracy: 0.001)
    }

    func testAnOrdinaryNightWithoutEnoughHistoryShowsNothing() {
        let rows = (0..<40).map { row($0, sleep: 420, hr: 52, hrv: 55, charge: 70) }
        XCTAssertNil(SimilarDaysRead.nights(like: day(39), rows: rows, journal: [], calendar: calendar))
    }

    func testTheFortnightAroundTheNightIsLeftOut() throws {
        var rows = (0..<200).map { i -> DailyMetric in
            let a = Double((i * 37) % 101) / 100, b = Double((i * 53) % 97) / 96
            return row(i, sleep: 410 + 70 * a, hr: 50 + Int(5 * b), hrv: 50 + 20 * b, charge: 60 + 30 * a)
        }
        rows.append(row(200, sleep: 440, hr: 52, hrv: 60, charge: 70))
        let finding = try XCTUnwrap(SimilarDaysRead.nights(like: day(200), rows: rows, journal: [], calendar: calendar))
        let near = Set((193...207).map(day))
        XCTAssertTrue(finding.nights.allSatisfy { !near.contains($0.day) })
    }

    // MARK: More cases

    func testADailyHabitIsNoFindingButWhatCameMoreOftenIs() throws {
        // Medication every evening; alcohol only before the restless nights.
        var rows: [DailyMetric] = []
        var journal: [JournalEntry] = []
        let restless = Set(stride(from: 20, to: 300, by: 25))
        for i in 0..<320 {
            journal.append(JournalEntry(day: day(i - 1), question: "Medication", answeredYes: true, notes: nil))
            if restless.contains(i) {
                rows.append(row(i, sleep: 330 + Double(i % 7), hr: 62, hrv: 31, charge: 35, restless: true))
                journal.append(JournalEntry(day: day(i - 1), question: "Alcohol", answeredYes: true, notes: nil))
            } else {
                let a = Double((i * 37) % 101) / 100, b = Double((i * 53) % 97) / 96
                rows.append(row(i, sleep: 410 + 70 * a, hr: 50 + Int(5 * b), hrv: 50 + 20 * b, charge: 60 + 30 * a))
            }
        }
        rows.append(row(330, sleep: 333, hr: 62, hrv: 31, charge: 30, restless: true))
        let finding = try XCTUnwrap(SimilarDaysRead.nights(like: day(330), rows: rows, journal: journal, calendar: calendar))
        XCTAssertEqual(finding.eveningBefore.map(\.label), ["Alcohol"], "medication comes every evening, so it is no finding")
        XCTAssertTrue(finding.nights.allSatisfy { $0.eveningBefore.contains("Medication") })
    }

    func testANoAnswerIsNotCounted() throws {
        var rows: [DailyMetric] = []
        var journal: [JournalEntry] = []
        let restless = Set(stride(from: 20, to: 300, by: 25))
        for i in 0..<320 {
            if restless.contains(i) {
                rows.append(row(i, sleep: 330 + Double(i % 7), hr: 62, hrv: 31, charge: 35, restless: true))
                journal.append(JournalEntry(day: day(i - 1), question: "Alcohol", answeredYes: false, notes: nil))
            } else {
                let a = Double((i * 37) % 101) / 100, b = Double((i * 53) % 97) / 96
                rows.append(row(i, sleep: 410 + 70 * a, hr: 50 + Int(5 * b), hrv: 50 + 20 * b, charge: 60 + 30 * a))
            }
        }
        rows.append(row(330, sleep: 333, hr: 62, hrv: 31, charge: 30, restless: true))
        let finding = try XCTUnwrap(SimilarDaysRead.nights(like: day(330), rows: rows, journal: journal, calendar: calendar))
        XCTAssertTrue(finding.eveningBefore.isEmpty)
        XCTAssertEqual(finding.journalNights, 0)
    }

    func testANightWithoutSleepOrAMissingDayHasNoFinding() {
        let rows = (0..<200).map { i -> DailyMetric in
            let a = Double((i * 37) % 101) / 100
            return row(i, sleep: 410 + 70 * a, hr: 52, hrv: 55, charge: 70)
        }
        XCTAssertNil(SimilarDaysRead.nights(like: day(250), rows: rows, journal: [], calendar: calendar), "no row that day")
        let empty = DailyMetric(day: day(201), totalSleepMin: 0, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                                disturbances: nil, restingHr: 52, avgHrv: 55, recovery: 70, strain: nil, exerciseCount: nil)
        XCTAssertNil(SimilarDaysRead.nights(like: day(201), rows: rows + [empty], journal: [], calendar: calendar))
        XCTAssertNil(SimilarDaysRead.nightRow(empty))
    }

    func testTheNightRowReadsSharesNotMinutes() throws {
        let r = try XCTUnwrap(SimilarDaysRead.nightRow(row(0, sleep: 400, hr: 50, hrv: 60, charge: 70)))
        XCTAssertEqual(r.values.count, SimilarDaysRead.nightDimensions.count)
        XCTAssertEqual(r.values[1] ?? -1, 0.18, accuracy: 1e-9, "deep sleep as a share of the night")
        XCTAssertEqual(r.values[2] ?? -1, 0.22, accuracy: 1e-9)
    }

    func testMoreOftenThanUsual() {
        XCTAssertTrue(SimilarDaysRead.moreOftenThanUsual(count: 6, of: 8, usual: 20, of: 100))
        XCTAssertFalse(SimilarDaysRead.moreOftenThanUsual(count: 8, of: 8, usual: 95, of: 100), "a daily habit")
        XCTAssertFalse(SimilarDaysRead.moreOftenThanUsual(count: 3, of: 8, usual: 30, of: 100), "barely above usual")
        XCTAssertTrue(SimilarDaysRead.moreOftenThanUsual(count: 3, of: 8, usual: 0, of: 0), "no usual evenings at all")
        XCTAssertFalse(SimilarDaysRead.moreOftenThanUsual(count: 1, of: 0, usual: 0, of: 10))
    }

    func testShiftCrossesMonthsYearsAndLeapDays() {
        XCTAssertEqual(SimilarDaysRead.shift("2026-12-31", by: 1, calendar: calendar), "2027-01-01")
        XCTAssertEqual(SimilarDaysRead.shift("2028-03-01", by: -1, calendar: calendar), "2028-02-29")
        XCTAssertNil(SimilarDaysRead.shift("not a day", by: 1, calendar: calendar))
    }
}
