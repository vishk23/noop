import XCTest
import StrandAnalytics
@testable import StrandCore

final class ThrottledPersistenceTests: XCTestCase {
    private typealias State = StressOnsetDetector.State
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private final class Writes { var states: [State] = [] }
    /// Advances the keeper and collects what it hands back for writing.
    private func keep(_ k: inout ThrottledPersistence<State>, _ next: State, at t: Date, _ w: Writes) {
        if let v = k.advance(to: next, at: t) { w.states.append(v) }
    }

    func testTenMinutesOfPacketsWriteOnceAMinute() {
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: .initial)
        for second in 0...600 {
            keep(&keeper, State(baselineRMSSD: 40 + Double(second)), at: start.addingTimeInterval(Double(second)), writes)
        }
        XCTAssertEqual(writes.states.count, 10)
        XCTAssertEqual(keeper.value.baselineRMSSD, 640)
        // Every write is the newest state at that moment, not an older one.
        XCTAssertEqual(writes.states.last?.baselineRMSSD, 640)
    }

    func testTheFirstPacketAfterALaunchStartsTheMinuteRatherThanWriting() {
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: .initial)
        keep(&keeper, State(baselineRMSSD: 40), at: start, writes)
        keep(&keeper, State(baselineRMSSD: 41), at: start.addingTimeInterval(59), writes)
        XCTAssertTrue(writes.states.isEmpty)
        keep(&keeper, State(baselineRMSSD: 42), at: start.addingTimeInterval(60), writes)
        XCTAssertEqual(writes.states, [State(baselineRMSSD: 42)])
    }

    func testANudgeIsWrittenAtOnce() {
        for earlier in [false, true] {
            let writes = Writes()
            var keeper = StressStatePersistence.make(loaded: .initial)
            if earlier { keep(&keeper, State(baselineRMSSD: 40), at: start, writes) }
            let fired = State(baselineRMSSD: 41, wasBelow: true, lastFireAt: 1_000_001)
            keep(&keeper, fired, at: start.addingTimeInterval(1), writes)
            XCTAssertEqual(writes.states, [fired])
            XCTAssertEqual(keeper.persisted, fired)
        }
    }

    func testANudgeAlreadyStoredIsNotUrgentAgain() {
        let fired = State(baselineRMSSD: 41, wasBelow: true, lastFireAt: 1_000_001)
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: fired)
        keep(&keeper, State(baselineRMSSD: 42, wasBelow: true, lastFireAt: 1_000_001), at: start, writes)
        keep(&keeper, State(baselineRMSSD: 43, wasBelow: true, lastFireAt: 1_000_001), at: start.addingTimeInterval(5), writes)
        XCTAssertTrue(writes.states.isEmpty)
    }

    func testLeavingTheAppWritesTheOutstandingStateOnce() {
        var keeper = StressStatePersistence.make(loaded: .initial)
        XCTAssertNil(keeper.advance(to: State(baselineRMSSD: 40), at: start))
        XCTAssertEqual(keeper.flush(at: start), State(baselineRMSSD: 40))
        XCTAssertNil(keeper.flush(at: start))
    }

    func testAFlushStartsANewMinute() {
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: .initial)
        keep(&keeper, State(baselineRMSSD: 40), at: start, writes)
        if let v = keeper.flush(at: start.addingTimeInterval(30)) { writes.states.append(v) }
        keep(&keeper, State(baselineRMSSD: 41), at: start.addingTimeInterval(70), writes)
        XCTAssertEqual(writes.states, [State(baselineRMSSD: 40)])
        keep(&keeper, State(baselineRMSSD: 42), at: start.addingTimeInterval(90), writes)
        XCTAssertEqual(writes.states, [State(baselineRMSSD: 40), State(baselineRMSSD: 42)])
    }

    func testAnUnchangedStateIsNeverWritten() {
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: .initial)
        for second in 0...200 { keep(&keeper, .initial, at: start.addingTimeInterval(Double(second)), writes) }
        XCTAssertTrue(writes.states.isEmpty)
        XCTAssertNil(keeper.flush(at: start.addingTimeInterval(300)))
    }

    func testAClockSetBackDoesNotHoldTheNextWriteOff() {
        let writes = Writes()
        var keeper = StressStatePersistence.make(loaded: .initial)
        keep(&keeper, State(baselineRMSSD: 40), at: start, writes)
        keep(&keeper, State(baselineRMSSD: 41), at: start.addingTimeInterval(-3600), writes)
        XCTAssertEqual(writes.states, [State(baselineRMSSD: 41)])
    }

    func testTheIntervalIsOneMinute() {
        XCTAssertEqual(StressStatePersistence.interval, 60)
    }
}
