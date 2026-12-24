import XCTest
@testable import StrandAnalytics

/// "Your fitness" (Q74): each dimension against the wearer's own past, the biggest real change leading.
final class FitnessProfileTests: XCTestCase {
    func testAChangeSmallerThanTheMeasurementCanTellIsTheSame() {
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .endurance, now: 42, before: 41)).direction, .same)
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .endurance, now: 43, before: 41)).direction, .better)
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .movement, now: 7_300, before: 8_000)).direction, .same)
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .movement, now: 6_000, before: 8_000)).direction, .worse)
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .strength, now: 100, before: nil)).direction, .unknown)
    }

    func testLowerWaistToHeightIsBetter() {
        XCTAssertEqual(FitnessProfile.change(.init(dimension: .body, now: 0.52, before: 0.55)).direction, .better)
    }

    func testTheBiggestRealChangeLeadsAndTheBodyNever() {
        let p = FitnessProfile.profile([
            .init(dimension: .endurance, now: 44, before: 40),     // +10 %
            .init(dimension: .strength, now: 103, before: 100),    // +3 %
            .init(dimension: .movement, now: 7_900, before: 8_000),
            .init(dimension: .body, now: 0.40, before: 0.55),
        ], showBody: true)
        XCTAssertEqual(p.headline?.dimension, .endurance)
        XCTAssertEqual(p.changes.count, 4)
        XCTAssertEqual(FitnessProfile.profile([.init(dimension: .body, now: 0.5, before: 0.6)]).changes.count, 0,
                       "the body is off by default")
        XCTAssertNil(FitnessProfile.profile([.init(dimension: .movement, now: 8_100, before: 8_000)]).headline)
    }
}

final class FitnessProfileReadingTests: XCTestCase {
    private let today = "2026-12-01"

    func testEnduranceTakesTheLatestNowAndEightWeeksAgo() {
        let r = FitnessProfile.endurance([(day: "2026-11-25", value: 44), (day: "2026-10-05", value: 41),
                                         (day: "2026-09-01", value: 30)], today: today)
        XCTAssertEqual(r.now, 44)
        XCTAssertEqual(r.before, 41)
    }

    func testMovementNeedsTwoWeeksOfDaysInEachWindow() {
        var steps: [(day: String, value: Double)] = []
        for i in 0..<28 { steps.append((WeeklyDigestEngine.addDays(today, -i), 9_000)) }
        XCTAssertNil(FitnessProfile.movement(steps, today: today).before)
        for i in 42..<60 { steps.append((WeeklyDigestEngine.addDays(today, -i), 6_000)) }
        let r = FitnessProfile.movement(steps, today: today)
        XCTAssertEqual(r.now, 9_000)
        XCTAssertEqual(r.before, 6_000)
    }

    func testStrengthIsTheMedianRatioOfLiftsInBothWindows() {
        func p(_ day: String, _ e: Double) -> ExercisePerformancePoint {
            ExercisePerformancePoint(day: day, startTs: 0, workoutId: "", bestE1RMKg: e, heaviestSetKg: e,
                                     workingSetCount: 3, totalReps: 15, volumeLoadKg: 1_000, meanRpe: nil, rpeSetCount: 0)
        }
        let squat = [p("2026-10-01", 100), p("2026-11-25", 110)]
        let bench = [p("2026-10-01", 80), p("2026-11-25", 84)]
        let r = FitnessProfile.strength([squat, bench], today: today)
        XCTAssertEqual(r.before, 100)
        XCTAssertEqual(r.now!, 100 * (1.10 + 1.05) / 2, accuracy: 1e-9)
        XCTAssertNil(FitnessProfile.strength([squat], today: today).now, "one lift is not enough")
    }
}
