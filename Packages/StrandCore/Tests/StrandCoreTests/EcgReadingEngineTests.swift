import XCTest
import WhoopProtocol
import WhoopStore
@testable import StrandCore

/// The shared flow of one ECG reading (`EcgReadingEngine`).
final class EcgReadingEngineTests: XCTestCase {
    private func packet(seq: UInt32, progress: UInt8, flags: UInt8 = 0x0A, state: UInt8 = 1, result: UInt8 = 0,
                        avgHr: UInt8 = 0, unreadable: UInt8 = 0, variability: UInt16? = nil) -> LabradorR17 {
        LabradorR17(packetType: 43, headerSecondary: 0, sequence: seq, strapSeconds: 1_000 + seq, subseconds: 0,
                    signalQuality: .high, signalQualityRaw: 3, flags: EcgLabradorFlags(raw: flags),
                    arrhythmiaCheckResult: nil, arrhythmiaCheckResultRaw: result, classifierState: state,
                    progress: EcgHeartKeyProgress(raw: progress), unreadable: EcgUnreadableMask(raw: unreadable),
                    averageHR: avgHr, liveHR: 60, variabilityRaw: variability, reserved: 0, sampleCount: 100,
                    samples: Array(repeating: 5, count: 100), tail: [])
    }

    /// An engine whose start list was acknowledged at t = 1, and the run it belongs to.
    private func started() -> (EcgReadingEngine, UInt64) {
        var e = EcgReadingEngine()
        var run: UInt64 = 0
        for case .start(_, let r) in e.begin(wrist: .left, retry: false, ready: true, deviceId: "mg", identity: "", now: 0) { run = r }
        XCTAssertEqual(e.phase, .preparing)
        XCTAssertEqual(e.started(run: run, accepted: true, now: 1), [])
        XCTAssertEqual(e.phase, .waiting)
        return (e, run)
    }

    /// Runs to the verdict and returns the row to store.
    private func verdict(_ e: inout EcgReadingEngine, variability: UInt16? = nil) -> EcgReadingRow? {
        _ = e.packet(packet(seq: 1, progress: 20), now: 2, wall: 100)
        XCTAssertEqual(e.phase, .active)
        let effects = e.packet(packet(seq: 2, progress: 100, state: 2, result: 1, avgHr: 62, variability: variability), now: 3, wall: 101)
        for case .save(let row, let packets, _) in effects {
            XCTAssertEqual(packets.count, 2)
            return row
        }
        return nil
    }

    func testNotReadyFailsWithoutSendingAnything() {
        var e = EcgReadingEngine()
        XCTAssertEqual(e.begin(wrist: .left, retry: false, ready: false, deviceId: "mg", identity: "", now: 0), [])
        XCTAssertEqual(e.phase, .failed)
        XCTAssertEqual(e.failureReason, "notReady")
    }

    func testCompletesOnlyAfterTheSaveAndAConfirmedStop() throws {
        var (e, run) = started()
        let row = try XCTUnwrap(verdict(&e, variability: 48))
        XCTAssertEqual(row.id, "ecg_100000_1002")
        XCTAssertEqual(row.category, "sinusRhythm")
        XCTAssertEqual(e.phase, .finishing)
        XCTAssertEqual(e.saved(run: run, id: row.id, error: nil, now: 4), [.stop(run: run)])
        XCTAssertEqual(e.phase, .stopping)
        XCTAssertEqual(e.stopped(run: run, confirmed: true), [])
        XCTAssertEqual(e.phase, .completed)
        XCTAssertEqual(e.savedReadingId, row.id)
        XCTAssertFalse(e.cleanupIncomplete)
    }

    func testALateVariabilityIsStoredBeforeTheReadingCloses() throws {
        var (e, run) = started()
        let row = try XCTUnwrap(verdict(&e))
        XCTAssertEqual(e.saved(run: run, id: row.id, error: nil, now: 4), [])
        let late = e.packet(packet(seq: 3, progress: 100, state: 2, result: 1, avgHr: 62, variability: 51), now: 6, wall: 104)
        XCTAssertTrue(late.contains(.updateVariability(id: row.id, value: 51, run: run)))
        XCTAssertEqual(e.variabilitySaved(run: run, value: 51, ok: true), [.stop(run: run)])
    }

    func testWithoutAVariabilityItClosesAfterTheWait() throws {
        var (e, run) = started()
        let row = try XCTUnwrap(verdict(&e))
        _ = e.saved(run: run, id: row.id, error: nil, now: 4)
        XCTAssertEqual(e.tick(connected: true, now: 14), [])
        XCTAssertEqual(e.tick(connected: true, now: 15), [.stop(run: run)])
    }

    func testADropAfterTheVerdictKeepsTheReadingAndADropBeforeFailsIt() throws {
        var (e, run) = started()
        let row = try XCTUnwrap(verdict(&e))
        _ = e.saved(run: run, id: row.id, error: nil, now: 4)
        _ = e.disconnected()
        _ = e.stopped(run: run, confirmed: false)
        XCTAssertEqual(e.phase, .completed)
        XCTAssertTrue(e.cleanupIncomplete)

        var (early, earlyRun) = started()
        XCTAssertEqual(early.disconnected(), [.stop(run: earlyRun)])
        _ = early.stopped(run: earlyRun, confirmed: false)
        XCTAssertEqual(early.failureReason, "disconnected")
    }

    func testASaveThatFailsIsNotReportedAsCompleted() throws {
        var (e, run) = started()
        let row = try XCTUnwrap(verdict(&e, variability: 48))
        XCTAssertTrue(e.saved(run: run, id: row.id, error: "full", now: 4).contains(.stop(run: run)))
        _ = e.stopped(run: run, confirmed: true)
        XCTAssertEqual(e.phase, .failed)
        XCTAssertEqual(e.failureReason, "save")
        XCTAssertNil(e.savedReadingId)
    }

    func testSilenceTimesOutAndAnAnswerFromAnEarlierRunIsIgnored() {
        var (e, run) = started()
        XCTAssertEqual(e.tick(connected: true, now: 119), [])
        XCTAssertEqual(e.tick(connected: true, now: 120), [.stop(run: run)])
        _ = e.stopped(run: run, confirmed: true)
        XCTAssertEqual(e.failureReason, "noData")
        let again = e.begin(wrist: .right, retry: false, ready: true, deviceId: "mg", identity: "", now: 200)
        XCTAssertTrue(again.contains(.start(.right, run: run + 1)))
        XCTAssertEqual(e.started(run: run, accepted: true, now: 201), [])
        XCTAssertEqual(e.phase, .preparing)
    }

    func testARefusedStartFails() {
        var e = EcgReadingEngine()
        _ = e.begin(wrist: .left, retry: false, ready: true, deviceId: "mg", identity: "", now: 0)
        XCTAssertEqual(e.started(run: 1, accepted: false, now: 1), [.stop(run: 1)])
        _ = e.stopped(run: 1, confirmed: true)
        XCTAssertEqual(e.failureReason, "prepare")
    }
}

/// A lost stretch is as long as the strap's own clock says.
final class EcgReadingStripTests: XCTestCase {
    private func row(_ seq: Int, _ sec: Int?, _ sub: Int? = 0, gap: Bool = false, count: Int = 100) -> EcgReadingPacketRow {
        EcgReadingPacketRow(sequence: seq, strapSeconds: sec, strapSubseconds: sec == nil ? nil : sub, isPlaceholder: gap,
                            samples: gap ? [] : Array(repeating: 7, count: count))
    }

    func testPacketsWithoutALossFollowEachOther() {
        XCTAssertEqual(EcgReadingStrip.flatten([row(1, 10), row(2, 11, 900)]).count, 200)
        XCTAssertFalse(EcgReadingStrip.flatten([row(1, 10), row(2, 14)]).contains(nil))
    }

    func testAGapFollowsTheClock() {
        let short = EcgReadingStrip.flatten([row(1, 10, count: 50), row(2, nil, gap: true), row(3, 11, count: 50)])
        XCTAssertEqual(short.filter { $0 == nil }.count, 50)
        let long = EcgReadingStrip.flatten([row(1, 10), row(2, nil, gap: true), row(3, 13, 16_384)])
        XCTAssertEqual(long.filter { $0 == nil }.count, 250)
    }

    func testAnUnusableClockLeavesTheNominalSecond() {
        for second in [nil, 5, 900] as [Int?] {
            let strip = EcgReadingStrip.flatten([row(1, 10), row(2, nil, gap: true), row(3, second)])
            XCTAssertEqual(strip.filter { $0 == nil }.count, 100)
        }
        XCTAssertEqual(EcgReadingStrip.flatten([row(1, 10), row(2, nil, gap: true)]).count, 200)
    }

    func testTheDrawnTraceKeepsGapsAndLosesTheOffset() {
        let drawn = EcgReadingStrip.centered([Int16?](repeating: 400, count: 100) + [nil] + [Int16?](repeating: -90, count: 100))
        XCTAssertNil(drawn[100])
        XCTAssertEqual(drawn[50] ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(drawn[150] ?? 1, 0, accuracy: 0.001)
    }
}
