import XCTest
import Crypto
import StrandCore
import WhoopStore
import ZIPFoundation

/// A backup carries the fingerprint (SHA-256) of the checked database it holds, the write reads the whole
/// file back against it, and a restore refuses a file whose bytes changed after it was saved, before the
/// live store is touched.
///
/// The container check that ran before this only asked whether the ZIP's central directory opened and the
/// database entry was at least 100 bytes long. A single changed byte inside the compressed database passed
/// it, and the file was only found to be damaged at restore, which is when the original is gone.
final class BackupFingerprintTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("backup-fingerprint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func store(at name: String, day: String) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let store = try await WhoopStore(path: url.path)
        _ = try await store.upsertDailyMetrics([
            DailyMetric(day: day, totalSleepMin: 420, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                        disturbances: nil, restingHr: 50, avgHrv: 70, recovery: 80, strain: nil,
                        exerciseCount: nil)
        ], deviceId: "my-whoop")
        try await store.checkpointWAL()
        return url
    }

    private var manifest: Data {
        BackupArchive.manifestJSON(appVersion: "1", appBuild: "1", platform: "test")
    }

    private func writtenBackup(_ name: String = "NOOP.noopbak") async throws -> URL {
        let source = try await store(at: "source-\(name).sqlite", day: "2026-10-01")
        let backup = dir.appendingPathComponent(name)
        try BackupArchive.writeVerified(dbURL: source, to: backup, settingsJSON: Data("{}".utf8),
                                        manifestJSON: manifest, scratchRoot: dir)
        return backup
    }

    private func entryData(_ name: String, in backup: URL) throws -> Data {
        let archive = try Archive(url: backup, accessMode: .read)
        guard let entry = archive[name] else { throw CocoaError(.fileNoSuchFile) }
        var data = Data()
        _ = try archive.extract(entry) { data.append($0) }
        return data
    }

    /// A hand-built `.noopbak`: the database entry, then a manifest exactly as given.
    private func handBuiltBackup(database: URL, manifest: Data, name: String) throws -> URL {
        let backup = dir.appendingPathComponent(name)
        let archive = try Archive(url: backup, accessMode: .create)
        try archive.addEntry(with: BackupArchive.entryName, fileURL: database, compressionMethod: .deflate)
        let manifestFile = dir.appendingPathComponent("manifest-\(UUID().uuidString).json")
        try manifest.write(to: manifestFile)
        try archive.addEntry(with: BackupManifest.entryName, fileURL: manifestFile, compressionMethod: .deflate)
        return backup
    }

    /// Change one byte in the middle of the compressed database entry, the way a sync client or a dying disk
    /// does, leaving the ZIP's directory whole.
    private func flipAByteInsideTheDatabase(of backup: URL) throws {
        let archive = try Archive(url: backup, accessMode: .read)
        guard let entry = archive[BackupArchive.entryName] else { return XCTFail("no database entry") }
        let headerBytes = 30 + BackupArchive.entryName.utf8.count + 32   // local header, name, room for extras
        let offset = UInt64(headerBytes) + UInt64(entry.compressedSize / 2)
        XCTAssertGreaterThan(entry.compressedSize / 2, 64, "precondition: the flip lands inside the entry's data")
        let handle = try FileHandle(forUpdating: backup)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        let original = try handle.read(upToCount: 1) ?? Data([0])
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: Data([original[0] ^ 0xFF]))
    }

    // MARK: - Writing

    func testAWrittenBackupCarriesTheFingerprintOfTheDatabaseItHolds() async throws {
        let backup = try await writtenBackup()
        let database = try entryData(BackupArchive.entryName, in: backup)
        let manifestEntry = try entryData(BackupManifest.entryName, in: backup)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestEntry) as? [String: Any])

        let expected = SHA256.hash(data: database).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(fields[BackupArchive.fingerprintKey] as? String, expected)
        XCTAssertEqual(fields["platform"] as? String, "test", "the provenance fields stay as they were")
        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .verified)
    }

    // MARK: - Checking a file

    func testOneChangedByteInsideTheDatabaseIsDamagedThoughTheContainerStillOpens() async throws {
        let backup = try await writtenBackup()
        try flipAByteInsideTheDatabase(of: backup)

        XCTAssertEqual(BackupArchive.verifyWritten(at: backup), .intact,
                       "the old container check cannot see this, which is why the contents check exists")
        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .damaged)
    }

    func testADatabaseThatDoesNotMatchItsFingerprintIsDamaged() async throws {
        let database = try await store(at: "other.sqlite", day: "2026-10-03")
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        fields[BackupArchive.fingerprintKey] = String(repeating: "0", count: 64)
        let wrong = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        let backup = try handBuiltBackup(database: database, manifest: wrong, name: "mismatch.noopbak")

        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .damaged)
    }

    func testABackupFromBeforeFingerprintsIsNotCheckedRatherThanDamaged() async throws {
        let database = try await store(at: "legacy.sqlite", day: "2026-10-04")
        let backup = try handBuiltBackup(database: database, manifest: manifest, name: "legacy.noopbak")

        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .noFingerprint)
    }

    func testAFileCutShortIsDamaged() async throws {
        let backup = try await writtenBackup()
        let bytes = try Data(contentsOf: backup)
        try bytes.prefix(bytes.count / 2).write(to: backup)

        XCTAssertEqual(BackupArchive.verifyContents(at: backup), .damaged)
    }

    func testAFileThatCannotBeReadIsUnreadableNotDamaged() {
        let missing = dir.appendingPathComponent("not-here.noopbak")
        XCTAssertEqual(BackupArchive.verifyContents(at: missing), .unreadable,
                       "failing to look is no evidence against a file: the caller deletes a damaged one")
    }

    // MARK: - The second attempt

    func testADamagedFirstWriteIsDiscardedAndWrittenOnceMore() throws {
        var writes = 0
        var discards = 0
        var verdicts: [BackupArchive.ContentVerdict] = [.damaged, .verified]
        try BackupArchive.writeWithOneRetry(write: { writes += 1 },
                                            verify: { verdicts.removeFirst() },
                                            discard: { discards += 1 })
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(discards, 1, "only the damaged first file is removed")
    }

    func testTwoDamagedWritesFailAsIncompleteAndLeaveNoFile() {
        var writes = 0
        var discards = 0
        XCTAssertThrowsError(try BackupArchive.writeWithOneRetry(write: { writes += 1 },
                                                                 verify: { .damaged },
                                                                 discard: { discards += 1 })) { error in
            XCTAssertEqual(error as? BackupArchive.WriteError, .incomplete)
        }
        XCTAssertEqual(writes, 2, "one retry, not a loop")
        XCTAssertEqual(discards, 2)
    }

    func testAWriteThatCannotBeReadBackIsNeitherRetriedNorDeleted() {
        var writes = 0
        var discards = 0
        XCTAssertThrowsError(try BackupArchive.writeWithOneRetry(write: { writes += 1 },
                                                                 verify: { .unreadable },
                                                                 discard: { discards += 1 })) { error in
            XCTAssertEqual(error as? BackupArchive.WriteError, .unverified)
        }
        XCTAssertEqual(writes, 1)
        XCTAssertEqual(discards, 0)
    }

    // MARK: - Restoring

    func testADamagedBackupIsRefusedBeforeTheLiveStoreIsTouched() async throws {
        let backup = try await writtenBackup()
        try flipAByteInsideTheDatabase(of: backup)
        let live = try await store(at: "live.sqlite", day: "2026-09-01")

        let outcome = BackupArchive.restore(from: backup, toDatabaseAt: live.path, scratchRoot: dir,
                                            willReplaceDatabase: { XCTFail("a damaged file never swaps the store") },
                                            applySettings: { _ in XCTFail("no settings from a refused restore") })
        guard case .failure(.contentDamaged) = outcome else { return XCTFail("expected contentDamaged, got \(outcome)") }
    }

    func testABackupWhoseDatabaseDoesNotMatchItsFingerprintIsRefused() async throws {
        let database = try await store(at: "other.sqlite", day: "2026-10-03")
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        fields[BackupArchive.fingerprintKey] = String(repeating: "0", count: 64)
        let wrong = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        let backup = try handBuiltBackup(database: database, manifest: wrong, name: "mismatch.noopbak")
        let live = try await store(at: "live.sqlite", day: "2026-09-01")

        let outcome = BackupArchive.restore(from: backup, toDatabaseAt: live.path, scratchRoot: dir,
                                            willReplaceDatabase: { XCTFail("a mismatched file never swaps the store") },
                                            applySettings: { _ in })
        guard case .failure(.contentDamaged) = outcome else { return XCTFail("expected contentDamaged, got \(outcome)") }
    }

    func testABackupFromBeforeFingerprintsStillRestores() async throws {
        let database = try await store(at: "legacy.sqlite", day: "2026-10-04")
        let backup = try handBuiltBackup(database: database, manifest: manifest, name: "legacy.noopbak")
        let live = try await store(at: "live.sqlite", day: "2026-09-01")

        let outcome = BackupArchive.restore(from: backup, toDatabaseAt: live.path, scratchRoot: dir,
                                            applySettings: { _ in })
        guard case .imported = outcome else { return XCTFail("a legacy backup restores as before, got \(outcome)") }
    }
}
