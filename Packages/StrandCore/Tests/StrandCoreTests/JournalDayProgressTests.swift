import XCTest
@testable import StrandCore

final class JournalDayProgressTests: XCTestCase {
    func testFractionCountsOnlyTrackedQuestions() {
        XCTAssertEqual(JournalDayProgress.fraction(answered: ["a", "x"], tracked: ["a", "b"]), 0.5)
        XCTAssertEqual(JournalDayProgress.fraction(answered: ["a"], tracked: []), 0)
    }

    func testStreakStartsYesterdayWhenTodayIsOpen() {
        let days: Set<String> = ["2026-12-03", "2026-12-04", "2026-12-05"]
        XCTAssertEqual(JournalDayProgress.streak(answeredDays: days, today: "2026-12-06"), 3)
        XCTAssertEqual(JournalDayProgress.streak(answeredDays: days.union(["2026-12-06"]), today: "2026-12-06"), 4)
        XCTAssertEqual(JournalDayProgress.streak(answeredDays: ["2026-12-04"], today: "2026-12-06"), 0)
    }

    func testStreakCrossesMonthAndYear() {
        let days: Set<String> = ["2026-12-31", "2027-01-01"]
        XCTAssertEqual(JournalDayProgress.streak(answeredDays: days, today: "2027-01-01"), 2)
    }

    func testFillTakesOnlyOpenQuestionsTheDayBeforeAnswered() {
        let fill = JournalDayProgress.fillFromDayBefore(
            tracked: ["coffee", "alcohol", "sauna", "water"],
            dayAnswers: ["coffee": true], dayNumbers: [:],
            previousAnswers: ["coffee": false, "alcohol": false, "water": true], previousNumbers: ["water": 2])
        XCTAssertEqual(fill.answers, ["alcohol": false])
        XCTAssertEqual(fill.numbers, ["water": 2])
        XCTAssertEqual(fill.count, 2)
    }
}
