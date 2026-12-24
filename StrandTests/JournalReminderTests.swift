import XCTest
@testable import Strand

final class JournalReminderTests: XCTestCase {
    func testTodayAndAnEntryAheadCountForTonight() {
        XCTAssertTrue(JournalReminder.countsForTonight(day: "2026-12-03", today: "2026-12-03"))
        XCTAssertTrue(JournalReminder.countsForTonight(day: "2026-12-04", today: "2026-12-03"))
    }

    /// Answering yesterday late must not silence today's reminder.
    func testALateAnswerForYesterdayDoesNot() {
        XCTAssertFalse(JournalReminder.countsForTonight(day: "2026-12-02", today: "2026-12-03"))
    }

    /// The evening reminder asks about today, a morning one about the day before.
    func testAMorningReminderAsksAboutYesterday() {
        let calendar = Calendar.current
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 21))!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 8))!
        XCTAssertEqual(JournalReminder.day(askedAt: evening), "2026-12-03")
        XCTAssertEqual(JournalReminder.day(askedAt: morning), "2026-12-02")
    }
}
