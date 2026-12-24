import XCTest
@testable import StrandCore
import WhoopStore

/// The wearer's taps as the bounds of a detected night: only inside it, only inward, never below an hour.
final class SleepMarkBoundsTests: XCTestCase {
    private let h = 3_600

    func testABedtimeTapLaterThanTheDetectedStartMovesTheStart() {
        // Detected from 2 am (awake in bed) to 11 am; "going to sleep" tapped at 4 am.
        let b = SleepMarkBounds.bounds(start: 2 * h, end: 11 * h, bedtimes: [4 * h], wakes: [])
        XCTAssertEqual(b?.start, 4 * h)
        XCTAssertEqual(b?.end, 11 * h)
    }

    func testAWakeTapBeforeTheDetectedEndMovesTheEnd() {
        let b = SleepMarkBounds.bounds(start: 0, end: 9 * h, bedtimes: [], wakes: [7 * h])
        XCTAssertEqual(b?.start, 0)
        XCTAssertEqual(b?.end, 7 * h)
    }

    func testTapsOutsideTheNightOrOnTheWrongHalfChangeNothing() {
        XCTAssertNil(SleepMarkBounds.bounds(start: 0, end: 8 * h, bedtimes: [-h], wakes: [9 * h]), "outside")
        XCTAssertNil(SleepMarkBounds.bounds(start: 0, end: 8 * h, bedtimes: [6 * h], wakes: [h]),
                     "a bedtime late in the night or a wake early in it is no bound for this night")
    }

    func testANightIsNeverCutBelowAnHour() {
        XCTAssertNil(SleepMarkBounds.bounds(start: 0, end: 2 * h, bedtimes: [h - 60], wakes: [h + 60]))
    }

    func testSeveralTapsTakeTheLatestBedtimeAndTheEarliestWake() {
        let b = SleepMarkBounds.bounds(start: 0, end: 10 * h, bedtimes: [h, 2 * h], wakes: [8 * h, 9 * h])
        XCTAssertEqual(b?.start, 2 * h)
        XCTAssertEqual(b?.end, 8 * h)
    }

    // MARK: - Bounding a detected row, and telling the old locks from hand corrections (2026-12-11)

    private func row(_ start: Int, _ end: Int, edited: Bool = false, adjusted: Int? = nil) -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: end, efficiency: 0.9, restingHr: 50, avgHrv: 60,
                           stagesJSON: "[{\"start\":\(start),\"end\":\(end),\"stage\":\"light\"}]",
                           userEdited: edited, startTsAdjusted: adjusted)
    }

    func testABoundedRowStaysADetectedRowWithItsKeyAndClippedStages() throws {
        let b = try XCTUnwrap(SleepMarkBounds.bounded(row(2 * h, 11 * h), bedtimes: [4 * h], wakes: []))
        XCTAssertEqual(b.startTs, 2 * h, "the detected key stays, so the next pass finds its twin")
        XCTAssertEqual(b.effectiveStartTs, 4 * h)
        XCTAssertEqual(b.endTs, 11 * h)
        XCTAssertFalse(b.userEdited, "a tap never locks the night")
        XCTAssertFalse(b.stagesJSON?.contains("\(2 * h)") ?? true, "the stages before the tap are cut: \(b.stagesJSON ?? "")")
    }

    func testAHandCorrectedRowIsNotBoundedAgain() {
        XCTAssertNil(SleepMarkBounds.bounded(row(2 * h, 11 * h, edited: true), bedtimes: [4 * h], wakes: []))
    }

    func testTheOldLockIsToldFromAHandCorrection() {
        let tap = 4 * h + 9 * 60 + 12
        let lock = row(4 * h + 3 * 60, 5 * h + 33 * 60 + 39, edited: true, adjusted: tap)
        XCTAssertTrue(SleepMarkBounds.isMarkLocked(lock, bedtimes: [tap], wakes: []))
        XCTAssertFalse(SleepMarkBounds.isMarkLocked(row(4 * h, 11 * h, edited: true, adjusted: tap),
                                                    bedtimes: [tap], wakes: []), "a wake set in the picker")
        XCTAssertFalse(SleepMarkBounds.isMarkLocked(row(4 * h, 5 * h + 39, edited: true, adjusted: 4 * h + 600),
                                                    bedtimes: [4 * h + 600], wakes: []), "a tap on a whole minute")
        XCTAssertFalse(SleepMarkBounds.isMarkLocked(lock, bedtimes: [], wakes: []), "no tap at its start")
        XCTAssertFalse(SleepMarkBounds.isMarkLocked(lock, bedtimes: [tap], wakes: [lock.endTs]), "a wake tap is its end")
        XCTAssertFalse(SleepMarkBounds.isMarkLocked(row(4 * h, 5 * h + 39, adjusted: tap), bedtimes: [tap], wakes: []),
                       "a detected row is no lock")
    }
}
