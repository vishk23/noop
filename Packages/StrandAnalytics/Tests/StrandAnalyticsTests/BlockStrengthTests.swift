import XCTest
@testable import StrandAnalytics

final class BlockStrengthTests: XCTestCase {
    let from = "2026-10-05", to = "2026-11-29"   // an eight-week block

    func point(_ day: String, _ kg: Double?) -> ExercisePerformancePoint {
        .init(day: day, startTs: 0, workoutId: day, bestE1RMKg: kg, heaviestSetKg: nil, workingSetCount: 3,
              totalReps: 15, volumeLoadKg: 1000, meanRpe: nil, rpeSetCount: 0)
    }
    func lift(start: Double, end: Double) -> [ExercisePerformancePoint] {
        [point("2026-10-06", start), point("2026-10-20", (start + end) / 2), point("2026-11-26", end)]
    }

    func testTheStartOfTheBlockAgainstItsEnd() {
        let v = BlockStrength.verdict([lift(start: 100, end: 110), lift(start: 80, end: 84), lift(start: 60, end: 60)],
                                      from: from, to: to)
        XCTAssertEqual(v.lifts.map(\.direction), [.stronger, .stronger, .same])
        XCTAssertEqual(v.direction, .stronger)
        XCTAssertEqual(v.relative!, 0.05, accuracy: 0.0001)
    }

    func testOneLiftAloneIsUnclear() {
        let v = BlockStrength.verdict([lift(start: 100, end: 120)], from: from, to: to)
        XCTAssertEqual(v.lifts.first?.direction, .stronger)
        XCTAssertEqual(v.direction, .unclear)
    }

    func testAShortBlockTakesItsStartFromTheWeeksBefore() {
        let short = [point("2026-09-20", 100), point("2026-10-06", 101), point("2026-10-12", 104)]
        let v = BlockStrength.verdict([short, short], from: "2026-10-05", to: "2026-10-18")
        XCTAssertEqual(v.lifts.first?.startKg, 100)
        XCTAssertEqual(v.lifts.first?.endKg, 104)
        let none = BlockStrength.verdict([[point("2026-10-06", 101), point("2026-10-12", 104)]],
                                         from: "2026-10-05", to: "2026-10-18")
        XCTAssertEqual(none.lifts.first?.direction, .unclear)
    }

    func testTheSuggestionFollowsWhatHappened() {
        let stronger = BlockStrength.Verdict(lifts: [], direction: .stronger, relative: 0.05)
        XCTAssertEqual(BlockStrength.suggestion(stronger, done: 10, planned: 24), .adjustWeek)
        XCTAssertEqual(BlockStrength.suggestion(stronger, done: 22, planned: 24), .carryOn)
        XCTAssertEqual(BlockStrength.suggestion(stronger, done: 22, planned: 24, goalReached: true), .newGoal)
        XCTAssertEqual(BlockStrength.suggestion(.init(lifts: [], direction: .same, relative: 0), done: 22, planned: 24),
                       .adjustStimulus)
        XCTAssertEqual(BlockStrength.suggestion(.init(lifts: [], direction: .unclear, relative: nil), done: 5, planned: nil),
                       .measure)
    }

    func testProteinIsPerKilogramOverLoggedDays() {
        let days = (0..<10).map { (day: WeeklyDigestEngine.addDays(from, $0), grams: 160.0) }
        XCTAssertEqual(BlockStrength.proteinPerKg(days, weightKg: 100, from: from, to: to)!, 1.6, accuracy: 0.0001)
        XCTAssertNil(BlockStrength.proteinPerKg(Array(days.prefix(5)), weightKg: 100, from: from, to: to))
    }
}
