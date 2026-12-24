import XCTest
@testable import StrandAnalytics
import WhoopProtocol

/// Unit tests for the shared windowed step kernel `StepsCounter.stepsInWindow` (#398). The same
/// wrap-aware positive-delta math the daily total uses (see StepsDailyTests), but exercised directly and
/// order-independently so a manual-workout window can reuse it. Returns the RAW motion-tick total (before
/// the caller's `stepTicksPerStep` calibration). Mirrors the Android StepsCounterTest vectors value-for-value.
final class StepsCounterTests: XCTestCase {

    private func step(_ ts: Int, _ counter: Int, _ activityClass: Int? = nil) -> StepSample {
        StepSample(ts: ts, counter: counter, activityClass: activityClass)
    }

    func testSumsPositiveConsecutiveDeltas() {
        // counters 100 -> 150 -> 220 => deltas 50 + 70 = 120
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 100), step(60, 150), step(120, 220)]), 120)
    }

    func testSortsUnorderedInput() {
        // Same three samples shuffled — the kernel sorts by ts, so the result is identical (120).
        XCTAssertEqual(StepsCounter.stepsInWindow([step(120, 220), step(0, 100), step(60, 150)]), 120)
    }

    func testHandlesU16Wraparound() {
        // 65500 -> 20 wraps: (20 - 65500) & 0xFFFF = 56, a small real increment; then 20 -> 80 => 60.
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 65_500), step(60, 20), step(120, 80)]), 116)
    }

    func testFewerThanTwoSamplesIsNil() {
        XCTAssertNil(StepsCounter.stepsInWindow([]))
        XCTAssertNil(StepsCounter.stepsInWindow([step(0, 100)]))
    }

    func testNoForwardMovementIsNil() {
        // Flat counter across the window => no positive delta => nil (not 0).
        XCTAssertNil(StepsCounter.stepsInWindow([step(0, 500), step(60, 500), step(120, 500)]))
    }

    func testDropsBigGapDeltaAsBoundary() {
        // A jump >= 512 (sync-gap / reboot boundary) is dropped; the real 40 + 30 survive.
        // 100 -> 140 (=40) -> 5000 (=4860, dropped) -> 5030 (=30) => 70.
        XCTAssertEqual(StepsCounter.stepsInWindow(
            [step(0, 100), step(60, 140), step(120, 5_000), step(180, 5_030)]), 70)
    }

    func testMaxStepDeltaBoundaryIsExclusive() {
        // Exactly maxStepDelta (512) is dropped; 511 counts.
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 0), step(128, 512)]), nil)   // absolute guard
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 0), step(128, 511)]), 511)
    }

    func testRejectsPhysicallyImpossibleOneSecondSpikeButAllowsSameTicksAcrossTime() {
        XCTAssertNil(StepsCounter.stepsInWindow([step(0, 100), step(1, 107)]))
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 100), step(2, 107)]), 7)
        XCTAssertEqual(StepsCounter.stepsInWindow([step(0, 100), step(1, 104)]), 4)
    }

    func testClassedStreamCountsOnlyWalkAndRunDeltas() {
        // Attribute each counter delta to the later sample, matching the strap's per-record class.
        // still: +10 ignored; walk: +20; run: +15; unknown: +25 ignored => 35 locomotion ticks.
        XCTAssertEqual(StepsCounter.stepsInWindow([
            step(0, 100, 0),
            step(10, 110, 0),
            step(20, 130, 1),
            step(30, 145, 2),
            step(40, 170, nil),
        ]), 35)
    }

    func testLegacyUnclassedStreamKeepsCounterFallback() {
        // Rows written before activityClass existed must retain their historical estimate.
        XCTAssertEqual(StepsCounter.stepsInWindow([
            step(0, 100), step(10, 140), step(20, 170),
        ]), 70)
    }

    // MARK: - Slots

    func testSlotsAddUpToTheDayWhateverTheCorrection() {
        // Two ticks a second for an hour, walking, with a quarter of an hour of rest in the middle.
        var counter = 65_000
        let samples = (0..<3_600).map { second -> StepSample in
            let resting = (1_200..<2_100).contains(second)
            if !resting { counter = (counter + 2) & 0xFFFF }
            return step(600_000 + second, counter, resting ? 0 : 1)
        }
        for scale in [0.5, 1.0, 1.7, 7.3, 24.0] {
            let slots = StepsCounter.slots(samples, ticksPerStep: scale, slotSeconds: 300)
            let total = Int((Double(StepsCounter.stepsInWindow(samples)!) / scale).rounded())
            XCTAssertEqual(slots.reduce(0) { $0 + $1.steps }, total, "scale \(scale)")
            XCTAssertTrue(slots.allSatisfy { $0.startTs % 300 == 0 && $0.steps > 0 })
        }
        let starts = StepsCounter.slots(samples, ticksPerStep: 1, slotSeconds: 300).map(\.startTs)
        XCTAssertFalse(starts.contains(601_200) || starts.contains(601_500) || starts.contains(601_800),
                       "the rest holds no steps")
    }

    func testSlotsDropWhatTheDayDrops() {
        // Wrist motion without a walking class, then a counter jump: neither is a step.
        let samples = [step(0, 0, 0), step(10, 30, 0), step(20, 50, 1), step(21, 9_000, 1)]
        XCTAssertEqual(StepsCounter.slots(samples, ticksPerStep: 1, slotSeconds: 300),
                       [.init(startTs: 0, steps: 20)])
        XCTAssertEqual(StepsCounter.slots([], ticksPerStep: 1, slotSeconds: 300), [])
    }
}
