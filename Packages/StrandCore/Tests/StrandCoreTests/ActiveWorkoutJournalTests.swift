import XCTest
import WhoopProtocol
import StrandAnalytics
@testable import StrandCore

/// The running workout's durable snapshot (#529): it must survive the app being killed at any moment, and a
/// store must cost the same in the first minute and the second hour.
final class ActiveWorkoutJournalTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ActiveWorkoutJournalTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var directory: URL { root.appendingPathComponent("workout", isDirectory: true) }
    private func journal() -> ActiveWorkoutJournal { ActiveWorkoutJournal(directory: directory) }
    private let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let start = 1_700_000_000

    private func samples(_ count: Int, from offset: Int = 0) -> [HRSample] {
        (0..<count).map { HRSample(ts: start + 1 + offset + $0, bpm: 100 + (offset + $0) % 80) }
    }

    private func timeline(readings count: Int) -> WorkoutRecordingTimeline {
        var t = WorkoutRecordingTimeline(splitLengthM: 1000, zoneUpperBPM: [110, 130, 150, 170, 190])
        for i in 0..<count { t.recordHeartRate(100 + i % 80, at: Double(i) + 0.5) }
        t.markLap(at: 30)
        return t
    }

    private func snapshot(samples count: Int, readings: Int? = nil, workoutID: UUID? = nil,
                          sport: String = "Running") -> ActiveWorkoutSnapshot {
        let s = samples(count)
        return ActiveWorkoutSnapshot(
            startSec: start, sport: sport, samples: s,
            avgHr: s.isEmpty ? 0 : s.reduce(0) { $0 + $1.bpm } / s.count, peakHr: s.map(\.bpm).max() ?? 0,
            liveStrain: 4.2, targetZone: 3, gpsEnabled: true, pausedAtSec: nil, pausedDurationSec: 0,
            workoutID: workoutID ?? id, exactStart: Date(timeIntervalSince1970: Double(start) + 0.25),
            recording: timeline(readings: readings ?? count), exactPausedAt: nil, exactPausedDuration: 0)
    }

    private func size(_ url: URL) throws -> Int {
        // Read through URL resource values: the attribute dictionary lookup crashed (EXC_BAD_ACCESS while
        // hashing the key) under the release runner's older Swift runtime.
        try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    }

    private func appendRaw(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    // MARK: - Round trip

    func testStoreAndLoadRoundTripEveryFieldIncludingTimelineReadings() {
        let snap = snapshot(samples: 120)
        journal().store(snap)
        XCTAssertEqual(journal().load(), snap)
        XCTAssertEqual(journal().load()?.recording?.readings.count, 120)
    }

    func testTheStrapTheSamplesCameFromRoundTripsAndOlderSnapshotsCarryNone() throws {
        // Android tags each sample with the strap it came from; a restore must keep it, not take today's strap.
        var snap = snapshot(samples: 30)
        snap.deviceId = "whoop-AA:BB"
        journal().store(snap)
        XCTAssertEqual(journal().load()?.deviceId, "whoop-AA:BB")
        // A blob written before the field existed still decodes, with no strap named.
        let legacy = try XCTUnwrap(ActiveWorkoutSnapshot.encodeLegacy(snapshot(samples: 3)))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        object.removeValue(forKey: "deviceId")
        let old = try JSONSerialization.data(withJSONObject: object)
        XCTAssertNotNil(ActiveWorkoutSnapshot.decodeLegacy(old))
        XCTAssertNil(ActiveWorkoutSnapshot.decodeLegacy(old)?.deviceId)
    }

    func testAWorkoutWithNoSamplesYetIsStillRestored() {
        // A kill right after Start, before any heart rate arrived, must keep the start time.
        let snap = snapshot(samples: 0, readings: 0)
        journal().store(snap)
        XCTAssertEqual(journal().load(), snap)
    }

    func testNothingStoredLoadsNil() {
        XCTAssertNil(journal().load())
    }

    func testSuccessiveStoresInOneProcessEqualTheLatestSnapshot() {
        let j = journal()
        for count in [0, 1, 10, 11, 50, 300] { j.store(snapshot(samples: count)) }
        XCTAssertEqual(journal().load(), snapshot(samples: 300))
    }

    // MARK: - Cost does not grow with the session

    func testAStoreAppendsOnlyNewSamplesAndTheHeaderStaysTheSameSize() throws {
        let j = journal()
        j.store(snapshot(samples: 10))
        let headerEarly = try size(j.headerURL)
        let logBefore = try size(j.logURL)
        j.store(snapshot(samples: 20))
        let tenLines = try size(j.logURL) - logBefore

        // An hour in: the same ten new samples write the same number of bytes, and the header has not grown.
        j.store(snapshot(samples: 3600))
        let logHourIn = try size(j.logURL)
        j.store(snapshot(samples: 3610))
        XCTAssertEqual(try size(j.logURL) - logHourIn, tenLines, accuracy: 40)
        XCTAssertEqual(try size(j.headerURL), headerEarly, accuracy: 16)
        XCTAssertEqual(journal().load(), snapshot(samples: 3610))
    }

    func testPlanAppendsWhileTheWrittenListsAreUnchangedAndRewritesOtherwise() {
        let written = ActiveWorkoutJournal.state(after: snapshot(samples: 10))
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: written, for: snapshot(samples: 15)),
                       .append(samplesFrom: 10, readingsFrom: 10))
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: nil, for: snapshot(samples: 15)), .full)
        // Another workout, a list that shrank, or a written sample that changed: rewrite.
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: written, for: snapshot(samples: 15, workoutID: UUID())), .full)
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: written, for: snapshot(samples: 5)), .full)
        var changed = snapshot(samples: 15)
        changed.samples[9] = HRSample(ts: changed.samples[9].ts, bpm: 199)
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: written, for: changed), .full)
        XCTAssertEqual(ActiveWorkoutJournal.plan(after: written, for: snapshot(samples: 15, readings: 3)), .full)
    }

    // MARK: - Kill at any point

    func testAKillInTheMiddleOfAnAppendKeepsEveryCompleteSample() throws {
        let j = journal()
        j.store(snapshot(samples: 40))
        // The kill cut the next record short, in the middle of a number that would still parse on its own.
        try appendRaw(#"{"s":{"ts":1700000999,"bpm":14"#, to: j.logURL)
        let restored = journal().load()
        XCTAssertEqual(restored, snapshot(samples: 40))
    }

    func testAfterARelaunchTheFirstStoreRewritesSoNoRecordIsGluedToATornLine() throws {
        let j = journal()
        j.store(snapshot(samples: 40))
        try appendRaw(#"{"s":{"ts":17000"#, to: j.logURL)
        // The relaunched app restores, keeps recording and stores again with a fresh journal.
        let relaunched = journal()
        XCTAssertEqual(relaunched.load()?.samples.count, 40)
        relaunched.store(snapshot(samples: 45))
        relaunched.store(snapshot(samples: 50))
        XCTAssertEqual(journal().load(), snapshot(samples: 50))
    }

    func testBytesACrashLeftBehindAreSkippedAndEveryCompleteLineIsKept() throws {
        let j = journal()
        j.store(snapshot(samples: 5))
        try appendRaw("\u{0}\u{0}\u{0}\n{not json}\n", to: j.logURL)
        try appendRaw(#"{"s":{"ts":1700000006,"bpm":130}}"# + "\n", to: j.logURL)
        XCTAssertEqual(journal().load()?.samples.count, 6)
    }

    func testAKillBetweenTheHeaderAndTheLogOfAFullRewriteKeepsTheOlderSamples() throws {
        let j = journal()
        j.store(snapshot(samples: 30))
        // A fresh process rewrites the header first; the kill lands before its log replaced the old one.
        let header = try ActiveWorkoutJournal.encodeHeader(snapshot(samples: 35))
        try header.write(to: j.headerURL, options: .atomic)
        let restored = journal().load()
        XCTAssertEqual(restored?.samples, samples(30))
        XCTAssertEqual(restored?.sport, "Running")
    }

    func testALogFromAnotherWorkoutIsNeverPairedWithTheHeader() throws {
        let j = journal()
        j.store(snapshot(samples: 30))
        let other = snapshot(samples: 0, readings: 0, workoutID: UUID(), sport: "Cycling")
        try ActiveWorkoutJournal.encodeHeader(other).write(to: j.headerURL, options: .atomic)
        let restored = journal().load()
        XCTAssertEqual(restored?.sport, "Cycling")
        XCTAssertEqual(restored?.samples, [])
        XCTAssertEqual(restored?.recording?.readings, [])
    }

    func testALogWithoutAHeaderIsNoWorkout() throws {
        let j = journal()
        j.store(snapshot(samples: 30))
        try FileManager.default.removeItem(at: j.headerURL)
        XCTAssertNil(journal().load())
    }

    func testAnUnreadableHeaderIsNoWorkout() throws {
        let j = journal()
        j.store(snapshot(samples: 3))
        try Data("garbage".utf8).write(to: j.headerURL)
        XCTAssertNil(journal().load())
    }

    func testAFailedAppendMakesTheNextStoreRewrite() throws {
        let j = journal()
        j.store(snapshot(samples: 10))
        try FileManager.default.removeItem(at: j.logURL)
        j.store(snapshot(samples: 20))     // the append fails: no log to append to
        j.store(snapshot(samples: 25))     // so this one rewrites both files
        XCTAssertEqual(journal().load(), snapshot(samples: 25))
    }

    // MARK: - End of the session

    func testClearDeletesBothFiles() {
        let j = journal()
        j.store(snapshot(samples: 10))
        j.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: j.headerURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: j.logURL.path))
        XCTAssertNil(journal().load())
        // The next workout starts from nothing rather than appending to the cleared one.
        j.store(snapshot(samples: 2, workoutID: UUID()))
        XCTAssertEqual(journal().load()?.samples.count, 2)
    }

    // MARK: - Migration from the UserDefaults blob

    func testALegacySnapshotIsMovedIntoTheJournalAndThenItsKeyMayGo() throws {
        let legacy = try XCTUnwrap(ActiveWorkoutSnapshot.encodeLegacy(snapshot(samples: 25)))
        let first = journal().load(migratingLegacy: legacy)
        XCTAssertEqual(first.snapshot, snapshot(samples: 25))
        XCTAssertTrue(first.removeLegacy)
        // The key is gone on the next launch: the journal alone restores the workout.
        let second = journal().load(migratingLegacy: nil)
        XCTAssertEqual(second.snapshot, snapshot(samples: 25))
        XCTAssertFalse(second.removeLegacy)
    }

    func testAKillAfterTheMigrationWroteButBeforeTheKeyWentKeepsTheJournal() throws {
        let legacy = try XCTUnwrap(ActiveWorkoutSnapshot.encodeLegacy(snapshot(samples: 25)))
        _ = journal().load(migratingLegacy: legacy)
        // The journal has since moved on; the key that is still there is older and only goes away.
        journal().store(snapshot(samples: 40))
        let next = journal().load(migratingLegacy: legacy)
        XCTAssertEqual(next.snapshot, snapshot(samples: 40))
        XCTAssertTrue(next.removeLegacy)
    }

    func testALegacySnapshotThatCannotBeWrittenIsStillRestoredAndItsKeyKept() throws {
        // The journal's directory cannot be created: a file sits where it should be.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: directory)
        let legacy = try XCTUnwrap(ActiveWorkoutSnapshot.encodeLegacy(snapshot(samples: 25)))
        let result = journal().load(migratingLegacy: legacy)
        XCTAssertEqual(result.snapshot, snapshot(samples: 25))
        XCTAssertFalse(result.removeLegacy)
    }

    func testAnUnreadableLegacyBlobIsDroppedAndRestoresNothing() {
        let result = journal().load(migratingLegacy: Data("not json".utf8))
        XCTAssertNil(result.snapshot)
        XCTAssertTrue(result.removeLegacy)
        XCTAssertEqual(ActiveWorkoutJournal.migrationDecision(journalHasWorkout: false, legacy: nil), .none)
        XCTAssertEqual(ActiveWorkoutJournal.migrationDecision(journalHasWorkout: false, legacy: Data()), .none)
    }

    func testALegacyBlobFromBeforeTargetZonesStillMigrates() throws {
        struct Oldest: Codable { var startSec: Int; var sport: String; var samples: [HRSample]
                                 var avgHr: Int; var peakHr: Int; var liveStrain: Double }
        let legacy = try JSONEncoder().encode(Oldest(startSec: start, sport: "Cycling",
                                                     samples: samples(3), avgHr: 101, peakHr: 102, liveStrain: 1))
        let result = journal().load(migratingLegacy: legacy)
        XCTAssertEqual(result.snapshot?.sport, "Cycling")
        XCTAssertEqual(result.snapshot?.samples, samples(3))
        XCTAssertNil(result.snapshot?.targetZone)
        XCTAssertNil(result.snapshot?.gpsEnabled)
        XCTAssertTrue(result.removeLegacy)
        XCTAssertEqual(journal().load()?.samples, samples(3))
    }

    // MARK: - Bound checks on untrusted persisted values

    func testOutOfRangeValuesAreDroppedOrClamped() {
        var dirty = snapshot(samples: 0, readings: 0)
        dirty.samples = [HRSample(ts: start + 1, bpm: 150), HRSample(ts: start + 2, bpm: 0),
                         HRSample(ts: start + 3, bpm: 400), HRSample(ts: 0, bpm: 120)]
        dirty.avgHr = -5
        dirty.peakHr = -9
        dirty.liveStrain = -3
        dirty.targetZone = 9
        dirty.pausedDurationSec = -5
        journal().store(dirty)
        let restored = journal().load()
        XCTAssertEqual(restored?.samples, [HRSample(ts: start + 1, bpm: 150)])
        XCTAssertEqual(restored?.avgHr, 0)
        XCTAssertEqual(restored?.peakHr, 0)
        XCTAssertEqual(restored?.liveStrain, 0)
        XCTAssertNil(restored?.targetZone)
        XCTAssertEqual(restored?.pausedDurationSec, 0)
    }

    func testANonPositiveStartIsNoWorkout() {
        var bad = snapshot(samples: 3)
        bad.startSec = 0
        journal().store(bad)
        XCTAssertNil(journal().load())
        XCTAssertNil(ActiveWorkoutSnapshot.decodeLegacy(ActiveWorkoutSnapshot.encodeLegacy(bad)))
    }

    func testADamagedReadingIsDroppedWithoutLosingTheTimeline() throws {
        let j = journal()
        j.store(snapshot(samples: 5))
        // Out of range, then out of order: neither could have come from recordHeartRate.
        try appendRaw(#"{"r":{"seconds":99,"bpm":500,"zone":2}}"# + "\n", to: j.logURL)
        try appendRaw(#"{"r":{"seconds":1,"bpm":120,"zone":2}}"# + "\n", to: j.logURL)
        let restored = journal().load()
        XCTAssertNotNil(restored?.recording)
        XCTAssertEqual(restored?.recording?.readings, timeline(readings: 5).readings)
        XCTAssertEqual(restored?.recording?.laps.count, 1)
    }

    func testLegacyDecodeRejectsNilEmptyAndGarbage() {
        XCTAssertNil(ActiveWorkoutSnapshot.decodeLegacy(nil))
        XCTAssertNil(ActiveWorkoutSnapshot.decodeLegacy(Data()))
        XCTAssertNil(ActiveWorkoutSnapshot.decodeLegacy(Data("{\"unexpected\":1}".utf8)))
    }
}
