import XCTest
import GRDB
import StrandCore
import WhoopProtocol
import WhoopStore

/// A backup takes its real name only after it was read back, so an app stopped mid-write leaves a partial file
/// that is never listed as a backup and is removed on the next run, instead of a torn `.noopbak`.
final class BackupPartialWriteTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("backup-partial-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func source() async throws -> URL {
        let url = dir.appendingPathComponent("source.sqlite")
        let store = try await WhoopStore(path: url.path)
        _ = try await store.upsertDailyMetrics([
            DailyMetric(day: "2026-11-26", totalSleepMin: 420, efficiency: nil, deepMin: nil, remMin: nil,
                        lightMin: nil, disturbances: nil, restingHr: 50, avgHrv: 70, recovery: 80, strain: nil,
                        exerciseCount: nil)
        ], deviceId: "my-whoop")
        try await store.checkpointWAL()
        return url
    }

    private func write(_ source: URL, to dest: URL) throws {
        try BackupArchive.writeVerified(dbURL: source, to: dest, settingsJSON: nil,
                                        manifestJSON: BackupArchive.manifestJSON(appVersion: "1", appBuild: "1",
                                                                                platform: "test"),
                                        scratchRoot: dir)
    }

    func testAFinishedBackupHasItsRealNameAndNoPartialIsLeft() async throws {
        let folder = dir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent("noop-backup-20261126-162058.noopbak")
        try write(try await source(), to: dest)

        XCTAssertEqual(BackupArchive.verifyContents(at: dest), .verified)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(names, [dest.lastPathComponent], "only the finished backup is in the folder")
    }

    func testATornPartialFromAStoppedRunIsReplacedNotListed() async throws {
        let folder = dir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent("noop-backup-20261126-162058.noopbak")
        // What a run stopped mid-write leaves: the first bytes of a ZIP and no end.
        let partial = BackupArchive.partialURL(for: dest)
        try Data([0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0, count: 4096)).write(to: partial)
        XCTAssertFalse(partial.lastPathComponent.lowercased().hasSuffix(".noopbak"),
                       "a partial file never carries the ending a backup list looks for")

        try write(try await source(), to: dest)
        XCTAssertEqual(BackupArchive.verifyContents(at: dest), .verified)
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path))
    }

    func testLeftoverPartialsAreRemovedAndNothingElse() throws {
        let fm = FileManager.default
        let keep = ["noop-backup-20261209-163157.noopbak", "notes.txt", "other.partial"]
        let leftovers = ["noop-backup-20261124-042531.noopbak.partial", "NOOP-backup-2026-08-15.NOOPBAK.partial"]
        for name in keep + leftovers { try Data("x".utf8).write(to: dir.appendingPathComponent(name)) }

        XCTAssertEqual(BackupArchive.removeLeftoverPartials(in: dir), 2)
        let left = Set(try fm.contentsOfDirectory(atPath: dir.path))
        XCTAssertEqual(left, Set(keep))
    }

    func testAnUnfinishedNameIsRecognised() {
        XCTAssertTrue(BackupArchive.isLeftoverPartial("noop-backup-20261126-162058.noopbak.partial"))
        XCTAssertFalse(BackupArchive.isLeftoverPartial("noop-backup-20261126-162058.noopbak"))
        XCTAssertFalse(BackupArchive.isLeftoverPartial("photo.partial"))
    }
}
