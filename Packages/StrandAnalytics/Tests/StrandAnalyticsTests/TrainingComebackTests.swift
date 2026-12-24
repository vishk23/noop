import XCTest
@testable import StrandAnalytics

/// Breaks and the way back (Training Load plan §9.7, Q73).
final class TrainingComebackTests: XCTestCase {
    private func days(_ from: String, _ count: Int, every step: Int = 1) -> Set<String> {
        Set(stride(from: 0, to: count, by: step).map { WeeklyDigestEngine.addDays(from, $0) })
    }

    func testOnlySevenEmptyDaysInARowMakeABreak() {
        // Training on the 1st and the 8th: six empty days between, no break.
        let six = TrainingComeback.pauseDays(trainingDays: ["2026-11-01", "2026-11-08"],
                                             from: "2026-11-01", through: "2026-11-08")
        XCTAssertTrue(six.isEmpty, "a weekly session is a rhythm, not a break")
        // Training on the 1st and the 9th: seven empty days between.
        let seven = TrainingComeback.pauseDays(trainingDays: ["2026-11-01", "2026-11-09"],
                                               from: "2026-11-01", through: "2026-11-09")
        XCTAssertEqual(seven, days("2026-11-02", 7))
    }

    func testABreakStillRunningCountsAndDeclaredDaysJoin() {
        let running = TrainingComeback.pauseDays(trainingDays: ["2026-11-01"], from: "2026-11-01", through: "2026-11-10")
        XCTAssertEqual(running, days("2026-11-02", 9))
        let declared = TrainingComeback.pauseDays(trainingDays: ["2026-11-01", "2026-11-03"], from: "2026-11-01",
                                                  through: "2026-11-04", declared: ["2026-11-03", "2026-11-04"])
        XCTAssertEqual(declared, ["2026-11-04"], "a day trained on is never a pause day")
    }

    func testTheReadingSaysAwayThenLightWeekThenNothing() {
        let before = days("2026-10-01", 30, every: 2)       // every other day through 2026-10-29
        let away = TrainingComeback.reading(trainingDays: before, today: "2026-11-06")
        XCTAssertTrue(away.away)
        XCTAssertFalse(away.lightWeek)
        let back = before.union(["2026-11-08"])
        let light = TrainingComeback.reading(trainingDays: back, today: "2026-11-10")
        XCTAssertFalse(light.away)
        XCTAssertEqual(light.returnedOn, "2026-11-08")
        XCTAssertEqual(light.lightUntil, "2026-11-14")
        XCTAssertNil(TrainingComeback.reading(trainingDays: back, today: "2026-11-15").lightUntil)
        XCTAssertTrue(TrainingComeback.reading(trainingDays: back, today: "2026-11-09", declaredAway: true).away)
        XCTAssertEqual(TrainingComeback.reading(trainingDays: [], today: "2026-11-09"), .none)
    }

    /// The usual is frozen over a break: the first days back compare against the weeks before it, so a holiday
    /// never reads as a decline and the return is not "far above usual" against an emptied usual.
    func testABreakLeavesTheUsualWhereItWas() {
        var daily: [String: Double] = [:]
        var sessions: [String: Int] = [:]
        // Eight weeks at 40 a day every other day, then sixteen days away, then two days back.
        for d in days("2026-08-01", 56, every: 2) { daily[d] = 40; sessions[d] = 1 }
        for d in ["2026-10-13", "2026-10-14"] { daily[d] = 40; sessions[d] = 1 }
        let trained = Set(daily.keys)
        let pause = TrainingComeback.pauseDays(trainingDays: trained, from: "2026-08-01", through: "2026-10-14")
        XCTAssertFalse(pause.isEmpty)
        let frozen = LaneEngine.reading(dailyByDay: daily, activity: LaneActivity(sessionsByDay: sessions,
                                                                                  minutesByDay: sessions.mapValues { _ in 45 },
                                                                                  firstHistoryDay: "2026-08-01",
                                                                                  pauseDays: pause),
                                        lane: .cardio, through: "2026-10-12")
        XCTAssertNotEqual(frozen.band, .below, "away is not a decline")
        XCTAssertEqual(frozen.daysBelowUsual, 0)
        // Without the pause days the same history reads below usual.
        let unfrozen = LaneEngine.reading(dailyByDay: daily, activity: LaneActivity(sessionsByDay: sessions,
                                                                                    minutesByDay: sessions.mapValues { _ in 45 },
                                                                                    firstHistoryDay: "2026-08-01"),
                                          lane: .cardio, through: "2026-10-12")
        XCTAssertEqual(unfrozen.band, .below)
    }
}
