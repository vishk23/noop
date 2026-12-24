import XCTest
@testable import StrandAnalytics

/// Progression past linear gains (Q20, Q75): falling reps in reserve, load from the estimate, a lighter week
/// only when needed.
final class BlockProgressionTests: XCTestCase {
    func testRepsInReserveFallFromThreeToOneAcrossTheBlock() {
        XCTAssertEqual((1...4).map { BlockProgression.targetRIR(week: $0, blockWeeks: 4) }, [3, 2, 2, 1])
        XCTAssertEqual(BlockProgression.targetRIR(week: 1, blockWeeks: 1), 1)
    }

    func testTheLoadInvertsTheEstimateOverRepsPlusReserve() {
        let max = BlockProgression.estimatedMax(weightKg: 100, reps: 5, rir: 2)!
        XCTAssertEqual(max, 100 * (1 + 7.0 / 30), accuracy: 1e-9)
        XCTAssertEqual(BlockProgression.load(estimatedMaxKg: max, reps: 5, rir: 2, stepKg: 2.5)!, 100, accuracy: 1e-9)
        XCTAssertEqual(BlockProgression.load(estimatedMaxKg: max, reps: 5, rir: 1, stepKg: 2.5)!, 102.5, accuracy: 1e-9)
        XCTAssertNil(BlockProgression.load(estimatedMaxKg: max, reps: 12, rir: 3, stepKg: 2.5), "past the 12-rep ceiling")
    }

    private func s(_ day: String, _ e: Double, rpe: Double? = nil, w: Double = 100) -> BlockProgression.Session {
        .init(day: day, estimatedMaxKg: e, rpe: rpe, weightKg: w)
    }

    func testThreeSessionsBelowTheOwnNoiseCallForALighterWeek() {
        let steady = ["2026-11-01": 120.0, "2026-11-03": 121, "2026-11-05": 120, "2026-11-07": 122]
            .sorted { $0.key < $1.key }.map { s($0.key, $0.value) }
        let drop = [s("2026-11-09", 115), s("2026-11-11", 114), s("2026-11-13", 115)]
        XCTAssertEqual(BlockProgression.deload(steady + drop, inDeficit: false), .performanceDrop)
        XCTAssertNil(BlockProgression.deload(steady + drop, inDeficit: true), "a drop in a deficit is expected")
        let wobble = [s("2026-11-09", 121), s("2026-11-11", 119), s("2026-11-13", 122)]
        XCTAssertNil(BlockProgression.deload(steady + wobble, inDeficit: false))
    }

    func testTwoWeeksOfHigherEffortAtTheSameWeightCallForALighterWeek() {
        let creep = [s("2026-11-01", 120, rpe: 7), s("2026-11-05", 120, rpe: 8), s("2026-11-12", 120, rpe: 8.5)]
        XCTAssertEqual(BlockProgression.deload(creep, inDeficit: true), .effortCreep)
        let short = [s("2026-11-01", 120, rpe: 7), s("2026-11-05", 120, rpe: 8), s("2026-11-07", 120, rpe: 8)]
        XCTAssertNil(BlockProgression.deload(short, inDeficit: false), "less than a week apart")
        let fine = [s("2026-11-01", 120, rpe: 7), s("2026-11-05", 120, rpe: 7.5), s("2026-11-12", 120, rpe: 8)]
        XCTAssertNil(BlockProgression.deload(fine, inDeficit: false))
    }

    func testTheLighterWeekKeepsAboutHalfTheSets() {
        XCTAssertEqual(BlockProgression.deloadSets(10), 6)
        XCTAssertEqual(BlockProgression.deloadSets(4), 2)
        XCTAssertEqual(BlockProgression.deloadSets(1), 1)
    }
}
