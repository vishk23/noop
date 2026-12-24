import XCTest
import WhoopStore
@testable import StrandAnalytics

final class SleepGroupEditTests: XCTestCase {
    private let hour = 3_600
    private let t0 = 1_780_000_000

    private func fragment(_ start: Int, _ end: Int) -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: end, efficiency: nil, restingHr: nil,
                           avgHrv: nil, stagesJSON: nil)
    }

    private var splitNight: [CachedSleepSession] {
        [fragment(t0, t0 + 2 * hour),
         fragment(t0 + 3 * hour, t0 + 5 * hour),
         fragment(t0 + 8 * hour, t0 + 10 * hour)]
    }

    private func window(_ plan: SleepGroupEdit.Plan) -> (Int, Int) {
        (plan.clipped.map(\.effectiveStartTs).min()!, plan.clipped.map(\.endTs).max()!)
    }

    func testDrawnWindowBecomesWholeNightWindow() {
        let plan = SleepGroupEdit.plan(splitNight, newStartTs: t0 + hour, newEndTs: t0 + 6 * hour)
        XCTAssertEqual(window(plan).0, t0 + hour)
        XCTAssertEqual(window(plan).1, t0 + 6 * hour)
        XCTAssertEqual(plan.dropped.map(\.startTs), [t0 + 8 * hour])
    }

    func testInteriorFragmentsNarrowButDoNotStretch() {
        let plan = SleepGroupEdit.plan(splitNight, newStartTs: t0 - hour, newEndTs: t0 + 11 * hour)
        XCTAssertEqual(plan.clipped[1].effectiveStartTs, t0 + 3 * hour)
        XCTAssertEqual(plan.clipped[1].endTs, t0 + 5 * hour)
        XCTAssertEqual(window(plan).0, t0 - hour)
        XCTAssertEqual(window(plan).1, t0 + 11 * hour)
        XCTAssertTrue(plan.dropped.isEmpty)
    }

    func testSingleFragmentMatchesExistingEditSemantics() {
        let original = fragment(t0, t0 + 8 * hour)
        let plan = SleepGroupEdit.plan([original], newStartTs: t0 + hour, newEndTs: t0 + 7 * hour)
        XCTAssertEqual(plan.clipped.count, 1)
        XCTAssertEqual(plan.clipped[0].startTs, original.startTs, "the immutable key must not move")
        XCTAssertEqual(plan.clipped[0].effectiveStartTs, t0 + hour)
        XCTAssertEqual(plan.clipped[0].endTs, t0 + 7 * hour)
        XCTAssertTrue(plan.clipped[0].userEdited)
    }

    // MARK: - relocationPlan: the consented "Move anyway"

    /// The confirmed move: one carrier fragment takes the new window outright, everything else retires.
    /// Before this, consenting to the move reached `plan`, which can only return an empty plan for a
    /// disjoint window, so the whole edit was a silent no-op.
    func testRelocationMovesOneCarrierAndRetiresTheRest() {
        let plan = SleepGroupEdit.relocationPlan(splitNight, newStartTs: t0 + 20 * hour,
                                                 newEndTs: t0 + 22 * hour)
        XCTAssertEqual(plan.clipped.count, 1)
        XCTAssertEqual(plan.clipped[0].effectiveStartTs, t0 + 20 * hour)
        XCTAssertEqual(plan.clipped[0].endTs, t0 + 22 * hour)
        XCTAssertTrue(plan.clipped[0].userEdited)
        XCTAssertEqual(plan.dropped.count, 2)
        XCTAssertFalse(plan.dropped.contains { $0.startTs == plan.clipped[0].startTs })
    }

    /// The carrier is the LONGEST fragment, and its immutable key never moves.
    func testRelocationCarrierIsTheLongestFragment() {
        let group = [fragment(t0, t0 + hour),
                     fragment(t0 + 2 * hour, t0 + 8 * hour),   // longest
                     fragment(t0 + 9 * hour, t0 + 10 * hour)]
        let plan = SleepGroupEdit.relocationPlan(group, newStartTs: t0 + 30 * hour,
                                                 newEndTs: t0 + 36 * hour)
        XCTAssertEqual(plan.clipped[0].startTs, t0 + 2 * hour, "the immutable key must not move")
        XCTAssertEqual(plan.dropped.map(\.startTs).sorted(), [t0, t0 + 9 * hour])
    }

    /// An inverted or empty window is still refused — consent does not bypass the window guard.
    func testRelocationRefusesInvertedOrEmptyInput() {
        XCTAssertTrue(SleepGroupEdit.relocationPlan(splitNight, newStartTs: t0 + 6 * hour,
                                                    newEndTs: t0 + hour).clipped.isEmpty)
        XCTAssertTrue(SleepGroupEdit.relocationPlan([], newStartTs: t0, newEndTs: t0 + hour).clipped.isEmpty)
    }

    func testDisjointAndInvertedWindowsChangeNothing() {
        let disjoint = SleepGroupEdit.plan(splitNight, newStartTs: t0 + 20 * hour,
                                           newEndTs: t0 + 22 * hour)
        XCTAssertTrue(disjoint.clipped.isEmpty)
        XCTAssertTrue(disjoint.dropped.isEmpty)
        let inverted = SleepGroupEdit.plan(splitNight, newStartTs: t0 + 6 * hour,
                                           newEndTs: t0 + hour)
        XCTAssertTrue(inverted.clipped.isEmpty)
        XCTAssertTrue(inverted.dropped.isEmpty)
    }

    // MARK: - Rows sharing a detected onset across lanes (tester report 2026-12-15)

    private func row(_ start: Int, _ end: Int, lane: String, adjustedStart: Int? = nil) -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: end, efficiency: nil, restingHr: nil,
                           avgHrv: nil, stagesJSON: nil, userEdited: adjustedStart != nil,
                           startTsAdjusted: adjustedStart, deviceId: lane)
    }

    /// Two lanes can hold a row with the same detected onset. One overlapping the new window must not
    /// shelter its twin outside it: keyed by the onset alone, the twin was neither clipped nor dropped and
    /// stayed in the night, drawing the old edge.
    func testARowOutsideTheWindowIsDroppedEvenWhenItsOnsetTwinIsKept() {
        let inside = row(t0, t0 + 8 * hour, lane: "my-whoop-noop")
        // A corrected fragment whose bedtime was moved earlier than its detected onset, so it lies inside
        // the window while the other lane's row with the same onset lies after it.
        let twinInside = row(t0 + 9 * hour, t0 + 9 * hour, lane: "my-whoop-noop",
                             adjustedStart: t0 + 8 * hour + 1_800)
        let outside = row(t0 + 9 * hour, t0 + 10 * hour, lane: "my-whoop")
        let plan = SleepGroupEdit.plan([inside, twinInside, outside],
                                       newStartTs: t0, newEndTs: t0 + 8 * hour + 2_700)
        XCTAssertEqual(plan.clipped.map(\.deviceId), ["my-whoop-noop", "my-whoop-noop"])
        XCTAssertEqual(plan.dropped.map(\.deviceId), ["my-whoop"],
                       "the row outside the window goes, whatever its twin in the other lane does")
    }

    /// Each clipped fragment keeps the namespace it was read from, so the writer never has to match it
    /// back to the group by an onset that two lanes can share.
    func testClippedFragmentsKeepTheirLane() {
        let plan = SleepGroupEdit.plan([row(t0, t0 + 8 * hour, lane: "whoop-a-noop")],
                                       newStartTs: t0 + hour, newEndTs: t0 + 7 * hour)
        XCTAssertEqual(plan.clipped.first?.deviceId, "whoop-a-noop")
        let moved = SleepGroupEdit.relocationPlan([row(t0, t0 + 8 * hour, lane: "whoop-a-noop"),
                                                   row(t0, t0 + hour, lane: "my-whoop")],
                                                  newStartTs: t0 + 30 * hour, newEndTs: t0 + 36 * hour)
        XCTAssertEqual(moved.clipped.first?.deviceId, "whoop-a-noop")
        XCTAssertEqual(moved.dropped.map(\.deviceId), ["my-whoop"],
                       "the carrier's onset twin in the other lane is retired, not kept as the carrier")
    }

    func testGroupWindowSpansAllFragments() {
        let window = SleepGroupEdit.groupWindow(splitNight)
        XCTAssertEqual(window?.start, t0)
        XCTAssertEqual(window?.end, t0 + 10 * hour)
        XCTAssertNil(SleepGroupEdit.groupWindow([]))
    }
}
