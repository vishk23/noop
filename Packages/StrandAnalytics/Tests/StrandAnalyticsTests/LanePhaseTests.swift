import XCTest
@testable import StrandAnalytics

/// Training Load plan §9.3: no judgement before the usual is learned (Q10), the descriptive phase (Q7), and the one
/// WHO figure "enough?" and the lane guard share (Q69, Q76).
final class LanePhaseTests: XCTestCase {
    private func day(_ offset: Int) -> String { WeeklyDigestEngine.addDays("2026-01-01", offset) }

    private func steady(days: Int, load: Double, minutes: Double = 60)
    -> (byDay: [String: Double], activity: LaneActivity) {
        var byDay: [String: Double] = [:]
        for index in 0..<days { byDay[day(index)] = load }
        return (byDay, LaneActivity(sessionsByDay: byDay.mapValues { _ in 1 },
                                    minutesByDay: byDay.mapValues { _ in minutes }))
    }

    // MARK: Learning (Q10)

    func testNoBandForTheFirst28DaysAndTheDayIsNamed() {
        let history = steady(days: 40, load: 10)
        var series = history.byDay
        for index in 21..<28 { series[day(index)] = 40 }      // a heavy fourth week the early estimate would judge
        let early = LaneEngine.reading(dailyByDay: series, activity: history.activity, lane: .cardio,
                                       through: day(27))
        XCTAssertEqual(early.relative.maturity, .earlyEstimate, "the comparison exists")
        XCTAssertNil(early.band, "but no screen may judge it yet")
        XCTAssertNil(early.thresholds)
        XCTAssertEqual(early.guardState, .learning)
        XCTAssertEqual(early.learningDay, 28)
        XCTAssertTrue(early.isLearning)
        XCTAssertNil(early.phase)
        let first = LaneEngine.reading(dailyByDay: series, activity: history.activity, lane: .cardio, through: day(0))
        XCTAssertEqual(first.learningDay, 1)

        let after = LaneEngine.reading(dailyByDay: series, activity: history.activity, lane: .cardio, through: day(28))
        XCTAssertNil(after.learningDay)
        XCTAssertNotEqual(after.guardState, .learning)
        XCTAssertNotNil(after.band, "from day 29 the usual is established and the band shows")
    }

    /// The learning phase counts from the lane's first history day as the store holds it, not from the first day of
    /// whatever window the caller read: a long and a short lookback over the same history read the same learning
    /// state (review finding 5).
    func testTheLearningPhaseDoesNotDependOnTheLookback() {
        let history = steady(days: 200, load: 10)
        let through = day(199)
        func reading(lookback: Int) -> LaneReading {
            let from = day(199 - lookback)
            let window = history.byDay.filter { $0.key >= from }
            let activity = LaneActivity(sessionsByDay: window.mapValues { _ in 1 },
                                        minutesByDay: window.mapValues { _ in 60 }, firstHistoryDay: day(0))
            return LaneEngine.reading(dailyByDay: window, activity: activity, lane: .cardio, through: through)
        }
        let long = reading(lookback: 150), short = reading(lookback: 20)
        XCTAssertNil(long.learningDay)
        XCTAssertEqual(short.learningDay, long.learningDay, "a 20-day window is not a 21-day-old history")
        XCTAssertNotEqual(short.guardState, .learning)
        // Without the store's first day the window's first day stands in, which is the behaviour this replaces.
        let unknown = LaneEngine.reading(dailyByDay: history.byDay.filter { $0.key >= day(179) },
                                         activity: LaneActivity(sessionsByDay: [:]), lane: .cardio, through: through)
        XCTAssertEqual(unknown.learningDay, 21)
    }

    // MARK: Descriptive phase (Q7)

    func testPhaseTable() {
        XCTAssertEqual(LaneEngine.phase(band: .higher, followsHighPhase: false, daysBelowUsual: 0), .building)
        XCTAssertEqual(LaneEngine.phase(band: .higher, followsHighPhase: true, daysBelowUsual: 0), .peak)
        XCTAssertEqual(LaneEngine.phase(band: .muchHigher, followsHighPhase: false, daysBelowUsual: 0), .peak)
        XCTAssertEqual(LaneEngine.phase(band: .below, followsHighPhase: true, daysBelowUsual: 12), .easyWeek)
        XCTAssertEqual(LaneEngine.phase(band: .below, followsHighPhase: false, daysBelowUsual: 5), .easyWeek)
        XCTAssertNil(LaneEngine.phase(band: .below, followsHighPhase: false, daysBelowUsual: 20),
                     "a long run below usual is training less, not an easy week")
        XCTAssertNil(LaneEngine.phase(band: .usual, followsHighPhase: true, daysBelowUsual: 0))
        XCTAssertNil(LaneEngine.phase(band: nil, followsHighPhase: false, daysBelowUsual: 0))
    }

    func testReadingCarriesItsPhaseOnRead() {
        var history = steady(days: 70, load: 10)
        for index in 63..<70 { history.byDay[day(index)] = 14 }
        let r = LaneEngine.reading(dailyByDay: history.byDay, activity: history.activity, lane: .cardio,
                                   through: day(69))
        XCTAssertEqual(r.band, .higher)
        XCTAssertEqual(r.phase, .building)
    }

    func testAdviceOnlyWithAGoalDate() {
        let reading = LaneReading(day: "2026-05-01",
                                  relative: TrainingLoad.relativeLoad(daily: []), thresholds: nil, band: .muchHigher,
                                  guardState: .none, daysBelowUsual: 0, followsHighPhase: true, phase: .peak)
        XCTAssertEqual(LaneEngine.phaseReading(reading), LanePhaseReading(phase: .peak, advice: nil))
        XCTAssertEqual(LaneEngine.phaseReading(reading, goalDate: "2026-05-11")?.advice,
                       .easeOffBeforeGoal(daysToGo: 10))
        XCTAssertNil(LaneEngine.phaseReading(reading, goalDate: "2026-06-30")?.advice, "too far out to ease off")
        XCTAssertNil(LaneEngine.phaseReading(reading, goalDate: "2026-04-30")?.advice, "a goal date passed")
        let easy = LaneReading(day: "2026-05-01", relative: TrainingLoad.relativeLoad(daily: []), thresholds: nil,
                               band: .below, guardState: .none, daysBelowUsual: 3, followsHighPhase: false,
                               phase: .easyWeek)
        XCTAssertNil(LaneEngine.phaseReading(easy, goalDate: "2026-05-05")?.advice, "an easy week needs no advice")
    }

    // MARK: One WHO figure (Q69, Q76)

    func testEnoughAndTheLaneGuardShareTheWHOFigures() {
        XCTAssertEqual(EnoughTarget.guideline.minutesLow, WHOGuideline.minutesPerWeek)
        XCTAssertEqual(EnoughTarget.guideline.minutesHigh, WHOGuideline.upperMinutesPerWeek)
        XCTAssertEqual(LaneEngine.whoCardioMinutesPerWeek, Double(WHOGuideline.minutesPerWeek))
        XCTAssertEqual(LaneEngine.whoStrengthDaysPerWeek, Double(WHOGuideline.strengthDaysPerWeek))
        XCTAssertEqual(EnoughTarget.forFocus(.health, age: 40)?.minutesLow, WHOGuideline.minutesPerWeek)
        XCTAssertEqual(WHOGuideline.minutes(["2026-01-01": ActiveMinutesDay(sessionModerate: 20, everydayVigorous: 5)]),
                       ["2026-01-01": 30])
    }

    /// Long slow walks: plenty of session minutes, few WHO minutes. With the stored series the guard reads the
    /// WHO minutes, so the cap stays on, as it does for "enough?".
    func testCardioGuardReadsWHOMinutesWhenGiven() {
        let history = steady(days: 70, load: 10, minutes: 60)
        let base = LaneEngine.reading(dailyByDay: history.byDay, activity: history.activity, lane: .cardio,
                                      through: day(69))
        XCTAssertEqual(base.guardState, .none, "seven hours of walks a week clear the WHO minimum by length")
        let who = LaneActivity(sessionsByDay: history.activity.sessionsByDay, minutesByDay: history.activity.minutesByDay,
                               whoMinutesByDay: history.byDay.mapValues { _ in 10 })
        let read = LaneEngine.reading(dailyByDay: history.byDay, activity: who, lane: .cardio, through: day(69))
        XCTAssertEqual(read.guardState, .lowVolumeCap, "70 WHO minutes a week do not")
    }
}
