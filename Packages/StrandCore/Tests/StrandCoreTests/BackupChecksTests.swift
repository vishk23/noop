import XCTest
import StrandCore
import WhoopStore
import ZIPFoundation

/// The backup list's four states, the weekly check's choice, the bell's threshold and the test restore
/// (decision 2026-12-08).
final class BackupChecksTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("backup-checks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suite = "backup-checks-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suite)
    }

    private let day: Int64 = 24 * 60 * 60 * 1000

    private func file(_ name: String, size: Int64 = 1000, onDevice: Bool = true) -> BackupChecks.File {
        BackupChecks.File(name: name, size: size, onDevice: onDevice)
    }

    // MARK: - States

    func testAFileNobodyCheckedIsNotChecked() {
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .notChecked)
    }

    func testEachVerdictLandsInItsState() {
        BackupChecks.record(.verified, for: file("a"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.damaged, for: file("b"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.noFingerprint, for: file("c"), nowMs: 1, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .checked)
        XCTAssertEqual(BackupChecks.state(of: file("b"), defaults: defaults), .damaged)
        XCTAssertEqual(BackupChecks.state(of: file("c"), defaults: defaults), .notChecked)
    }

    func testAFileThatCouldNotBeReadKeepsWhatWasKnown() {
        BackupChecks.record(.verified, for: file("a"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.unreadable, for: file("a"), nowMs: 2, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .checked)
    }

    func testAChangedSizeIsADifferentFile() {
        BackupChecks.record(.verified, for: file("a", size: 1000), nowMs: 1, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a", size: 999), defaults: defaults), .notChecked)
    }

    func testAFingerprintMatchKeepsAThoroughCheckStanding() {
        BackupChecks.recordThorough(BackupChecks.ThoroughResult.passed, for: file("a"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.verified, for: file("a"), nowMs: 2, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .thoroughlyChecked)
        BackupChecks.record(.damaged, for: file("a"), nowMs: 3, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .damaged)
    }

    func testATestRestoreThatCouldNotRunChangesNothing() {
        BackupChecks.record(.verified, for: file("a"), nowMs: 1, defaults: defaults)
        BackupChecks.recordThorough(BackupChecks.ThoroughResult.needsSpace(10), for: file("a"), nowMs: 2, defaults: defaults)
        BackupChecks.recordThorough(BackupChecks.ThoroughResult.couldNotCheck("x"), for: file("a"), nowMs: 2, defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .checked)
    }

    func testRecordsOfFilesThatLeftTheFolderAreDropped() {
        BackupChecks.record(.verified, for: file("a"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.verified, for: file("b"), nowMs: 1, defaults: defaults)
        BackupChecks.keepOnly([file("b")], defaults: defaults)
        XCTAssertEqual(BackupChecks.state(of: file("a"), defaults: defaults), .notChecked)
        XCTAssertEqual(BackupChecks.state(of: file("b"), defaults: defaults), .checked)
    }

    // MARK: - The weekly check

    func testTheWeeklyCheckTakesOneFileOnTheDeviceThatWaitedLongest() {
        let now = 100 * day
        BackupChecks.record(.verified, for: file("recent"), nowMs: now - 2 * day, defaults: defaults)
        BackupChecks.record(.verified, for: file("old"), nowMs: now - 9 * day, defaults: defaults)
        BackupChecks.record(.verified, for: file("older"), nowMs: now - 20 * day, defaults: defaults)
        let files = [file("recent"), file("old"), file("older"), file("cloud", onDevice: false)]
        XCTAssertEqual(BackupChecks.dueForRecheck(files, nowMs: now, defaults: defaults)?.name, "older")
    }

    func testANeverCheckedFileGoesFirstAndADamagedOneNotAtAll() {
        let now = 100 * day
        BackupChecks.record(.damaged, for: file("bad"), nowMs: now - 30 * day, defaults: defaults)
        BackupChecks.record(.verified, for: file("old"), nowMs: now - 30 * day, defaults: defaults)
        XCTAssertEqual(BackupChecks.dueForRecheck([file("bad"), file("old"), file("new")], nowMs: now,
                                                  defaults: defaults)?.name, "new")
        XCTAssertEqual(BackupChecks.dueForRecheck([file("bad")], nowMs: now, defaults: defaults)?.name, nil)
    }

    func testAFileInTheCloudOnlyIsNeverDownloadedForTheWeeklyCheck() {
        XCTAssertNil(BackupChecks.dueForRecheck([file("cloud", onDevice: false)], nowMs: 100 * day, defaults: defaults))
    }

    func testNothingIsDueWithinTheWeek() {
        let now = 100 * day
        BackupChecks.record(.verified, for: file("a"), nowMs: now - 6 * day, defaults: defaults)
        XCTAssertNil(BackupChecks.dueForRecheck([file("a")], nowMs: now, defaults: defaults))
    }

    func testTheSuggestionIsTheNewestCheckedBackup() {
        BackupChecks.record(.damaged, for: file("newest"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.noFingerprint, for: file("legacy"), nowMs: 1, defaults: defaults)
        BackupChecks.record(.verified, for: file("good"), nowMs: 1, defaults: defaults)
        BackupChecks.recordThorough(BackupChecks.ThoroughResult.passed, for: file("older"), nowMs: 1, defaults: defaults)
        let newestFirst = [file("newest"), file("legacy"), file("good"), file("older")]
        XCTAssertEqual(BackupChecks.newestUsable(newestFirst, defaults: defaults)?.name, "good")
    }

    // MARK: - The bell

    func testAFailedWriteRingsAtOnceBecauseItWasAlreadyTriedTwice() {
        XCTAssertTrue(BackupChecks.noteRun(.writeFailed, defaults: defaults))
        XCTAssertTrue(BackupChecks.isFailing(defaults: defaults))
    }

    func testAnUnreachableFolderRingsTheSecondTimeInARow() {
        XCTAssertFalse(BackupChecks.noteRun(.folderUnavailable, defaults: defaults))
        XCTAssertFalse(BackupChecks.isFailing(defaults: defaults))
        XCTAssertTrue(BackupChecks.noteRun(.folderUnavailable, defaults: defaults))
    }

    func testASuccessClearsTheCount() {
        BackupChecks.noteRun(.writeFailed, defaults: defaults)
        XCTAssertFalse(BackupChecks.noteRun(.succeeded, defaults: defaults))
        XCTAssertFalse(BackupChecks.isFailing(defaults: defaults))
        XCTAssertFalse(BackupChecks.noteRun(.folderUnavailable, defaults: defaults))
    }

    // MARK: - Check thoroughly

    private func writtenBackup() async throws -> URL {
        let source = dir.appendingPathComponent("source.sqlite")
        let store = try await WhoopStore(path: source.path)
        _ = try await store.upsertDailyMetrics([
            DailyMetric(day: "2026-10-01", totalSleepMin: 420, efficiency: nil, deepMin: nil, remMin: nil,
                        lightMin: nil, disturbances: nil, restingHr: 50, avgHrv: 70, recovery: 80, strain: nil,
                        exerciseCount: nil)
        ], deviceId: "my-whoop")
        try await store.checkpointWAL()
        let backup = dir.appendingPathComponent("noop-backup-20261001-080000.noopbak")
        try BackupArchive.writeVerified(dbURL: source, to: backup, settingsJSON: Data("{}".utf8),
                                        manifestJSON: BackupArchive.manifestJSON(appVersion: "1", appBuild: "1",
                                                                                 platform: "test"),
                                        scratchRoot: dir)
        return backup
    }

    func testATestRestorePassesAndLeavesNothingBehind() async throws {
        let backup = try await writtenBackup()
        let scratch = dir.appendingPathComponent("scratch")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

        let result = await BackupChecks.thoroughCheck(at: backup, scratchRoot: scratch, availableBytes: .max)
        XCTAssertEqual(result, .passed)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: scratch.path), [],
                       "the throwaway copy is gone again")
    }

    func testATestRestoreDoesNotStartWithoutTheSpaceItNeeds() async throws {
        let backup = try await writtenBackup()
        let needed = try XCTUnwrap(BackupChecks.spaceNeeded(forBackupAt: backup))
        XCTAssertGreaterThan(needed, 64 * 1024 * 1024)
        let result = await BackupChecks.thoroughCheck(at: backup, scratchRoot: dir, availableBytes: needed - 1)
        XCTAssertEqual(result, .needsSpace(needed))
    }

    func testATestRestoreFindsAChangedByte() async throws {
        let backup = try await writtenBackup()
        let archive = try Archive(url: backup, accessMode: .read)
        let entry = try XCTUnwrap(archive[BackupArchive.entryName])
        let offset = UInt64(30 + BackupArchive.entryName.utf8.count + 32) + UInt64(entry.compressedSize / 2)
        let handle = try FileHandle(forUpdating: backup)
        try handle.seek(toOffset: offset)
        let original = try handle.read(upToCount: 1) ?? Data([0])
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: Data([original[0] ^ 0xFF]))
        try handle.close()

        let result = await BackupChecks.thoroughCheck(at: backup, scratchRoot: dir, availableBytes: .max)
        XCTAssertEqual(result, .damaged)
    }

    func testAMissingFileIsNotAVerdict() async {
        let result = await BackupChecks.thoroughCheck(at: dir.appendingPathComponent("gone.noopbak"),
                                                      scratchRoot: dir, availableBytes: .max)
        XCTAssertEqual(result, .couldNotCheck("unreadable"))
    }
}
