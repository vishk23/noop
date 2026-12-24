import XCTest
import WhoopProtocol
@testable import StrandAnalytics

/// Strokes and pedalling move the strap's motion counter like steps: two hours on the bike read as 25,000 steps
/// and a swim drew a bar of steps never taken (2026-12-02). The counters leave out the time of sessions without
/// footfalls they are handed.
final class NoFootfallStepExclusionTests: XCTestCase {
    private func sample(_ ts: Int, _ counter: Int, _ cls: Int? = 1) -> StepSample {
        StepSample(ts: ts, counter: counter, activityClass: cls)
    }

    /// A walk (ts 0–4), a swim (ts 10–14) the strap counted as walking, then a walk again (ts 20–24).
    private var day: [StepSample] {
        [sample(0, 0), sample(1, 2), sample(2, 4), sample(3, 6), sample(4, 8),
         sample(10, 10), sample(11, 12), sample(12, 14), sample(13, 16), sample(14, 18),
         sample(20, 20), sample(21, 22), sample(22, 24), sample(23, 26), sample(24, 28)]
    }

    func testWithoutExclusionsEveryPlausibleTickCounts() {
        XCTAssertEqual(StepsCounter.stepsInWindow(day), 28)
    }

    func testTicksInsideASessionWithoutFootfallsAreLeftOut() {
        // The increments ending at ts 10…14 lie in the swim; the one ending at ts 20 is after it.
        XCTAssertEqual(StepsCounter.stepsInWindow(day, excluding: [10 ..< 15]), 18)
    }

    func testTheEndOfAWindowIsExclusive() {
        XCTAssertEqual(StepsCounter.stepsInWindow(day, excluding: [10 ..< 14]), 20)
    }

    func testAWindowCoveringEverythingLeavesNoSteps() {
        XCTAssertNil(StepsCounter.stepsInWindow(day, excluding: [0 ..< 100]))
    }

    func testTheSleepAwareCounterLeavesTheSameTicksOutAndSaysSo() {
        let count = SleepAwareStepCounter.Accumulator(sleepSessions: [], hasActivityClasses: true,
                                                      excludedWindows: [10 ..< 15])
            .acceptPage(day).finish()
        XCTAssertEqual(count.totalTicks, 18)
        XCTAssertEqual(count.rejectedNoFootfallTicks, 10)
    }

    func testTheSleepAwareCounterWithoutExclusionsIsUnchanged() {
        XCTAssertEqual(SleepAwareStepCounter.count(day, sleepSessions: []).totalTicks, 28)
        XCTAssertEqual(SleepAwareStepCounter.count(day, sleepSessions: []).rejectedNoFootfallTicks, 0)
    }
}
