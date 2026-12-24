import XCTest
@testable import StrandTraining

/// The running plan's week past the run-walk ladder (Q37 to Q39): its size, its guards and its layout.
final class RunWeekPlannerTests: XCTestCase {
    private let three: [TrainingWeekday] = [.tuesday, .thursday, .sunday]
    private let five: [TrainingWeekday] = [.monday, .tuesday, .thursday, .friday, .sunday]

    func testTheWeekGrowsByTenPercentAndAFirstWeekStartsWhereAsked() {
        XCTAssertEqual(RunWeekPlanner.weekMinutes(lastWeekMinutes: nil, startMinutes: 120, weekIndex: 0,
                                                  weeksToRace: nil).minutes, 120)
        let grown = RunWeekPlanner.weekMinutes(lastWeekMinutes: 150, startMinutes: 120, weekIndex: 1, weeksToRace: nil)
        XCTAssertEqual(grown.minutes, 165)
        XCTAssertEqual(grown.reason, .grew)
    }

    func testEveryFourthWeekIsLighterAndHasNoHardSession() {
        let w = RunWeekPlanner.week(kind: .leisure, days: three, lastWeekMinutes: 200, startMinutes: 120,
                                    longestRecentMinutes: 80, weekIndex: 3, weeksToRace: nil)
        XCTAssertTrue(w.lighter)
        XCTAssertEqual(w.reason, .lighter)
        XCTAssertFalse(w.days.contains { $0.session == .threshold || $0.session == .intervals })
    }

    func testTheTwoWeeksBeforeARaceTaperAfterBosquet() {
        XCTAssertEqual(RunWeekPlanner.weekMinutes(lastWeekMinutes: 300, startMinutes: 120, weekIndex: 9,
                                                  weeksToRace: 1).minutes, 210)
        let raceWeek = RunWeekPlanner.weekMinutes(lastWeekMinutes: 210, startMinutes: 120, weekIndex: 10, weeksToRace: 0)
        XCTAssertEqual(raceWeek.minutes, 105)
        XCTAssertEqual(raceWeek.reason, .raceWeek)
        XCTAssertEqual(RunWeekPlanner.phase(weeksToRace: 12), .base)
        XCTAssertEqual(RunWeekPlanner.phase(weeksToRace: 6), .build)
        XCTAssertEqual(RunWeekPlanner.phase(weeksToRace: 3), .peak)
        XCTAssertNil(RunWeekPlanner.phase(weeksToRace: nil))
    }

    func testLeisureKeepsEightyPercentEasyWithOneOrTwoHardSessions() {
        let small = RunWeekPlanner.week(kind: .leisure, days: three, lastWeekMinutes: 150, startMinutes: 120,
                                        longestRecentMinutes: 90, weekIndex: 1, weeksToRace: nil)
        XCTAssertEqual(small.days.filter { $0.session == .threshold || $0.session == .intervals }.count, 1)
        XCTAssertGreaterThanOrEqual(RunWeekPlanner.easyShare(small), RunWeekPlanner.easyFloor)
        XCTAssertEqual(small.days.last?.session, .long)
        let big = RunWeekPlanner.week(kind: .leisure, days: five, lastWeekMinutes: 250, startMinutes: 120,
                                      longestRecentMinutes: 90, weekIndex: 1, weeksToRace: nil)
        XCTAssertEqual(big.days.filter { $0.session == .threshold || $0.session == .intervals }.count, 2)
        XCTAssertGreaterThanOrEqual(RunWeekPlanner.easyShare(big), RunWeekPlanner.easyFloor)
    }

    func testNoTwoHardDaysFollowEachOther() {
        let w = RunWeekPlanner.week(kind: .ambitious, days: TrainingWeekday.allCases, lastWeekMinutes: 300,
                                    startMinutes: 120, longestRecentMinutes: 100, weekIndex: 1, weeksToRace: 8)
        let hard = w.days.map { $0.session == .threshold || $0.session == .intervals || $0.session == .long }
        for i in 1..<hard.count { XCTAssertFalse(hard[i] && hard[i - 1], "day \(i)") }
    }

    func testNoSessionGoesPastTenPercentOverTheLongestRecentRun() {
        let w = RunWeekPlanner.week(kind: .leisure, days: three, lastWeekMinutes: 300, startMinutes: 120,
                                    longestRecentMinutes: 60, weekIndex: 1, weeksToRace: nil)
        XCTAssertTrue(w.days.allSatisfy { Double($0.minutes) <= 60 * RunWeekPlanner.sessionCeiling + 0.5 })
    }

    func testLeisureTakesAtMostFiveDays() {
        let w = RunWeekPlanner.week(kind: .leisure, days: TrainingWeekday.allCases, lastWeekMinutes: 200,
                                    startMinutes: 120, longestRecentMinutes: nil, weekIndex: 1, weeksToRace: nil)
        XCTAssertEqual(w.days.count, 5)
    }
}
