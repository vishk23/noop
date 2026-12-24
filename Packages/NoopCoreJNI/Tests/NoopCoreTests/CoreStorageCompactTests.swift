import GRDB
import XCTest
import WhoopProtocol
import WhoopStore
@testable import NoopCore

/// Android's nightly compaction (`storage.compact`, scheduled by `StoreCompactionWorker`): the core decides
/// everything, Kotlin only schedules and stops it.
final class CoreStorageCompactTests: XCTestCase {
    private let smallPolicy = StoreCompaction.Policy(minimumFreeFraction: 0.15, minimumFreeBytes: 1_048_576,
                                                     reserveBytes: 0)

    private func storeWithFreedPages() async throws -> (WhoopStore, String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("core-compact-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("noop-core.sqlite").path
        let store = try await WhoopStore(path: path)
        _ = try await store.insert(Streams(hr: (0..<2_000).map { HRSample(ts: 1_760_000_000 + $0, bpm: 60 + $0 % 30) }),
                                   deviceId: "my-whoop")
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TABLE padding (id INTEGER PRIMARY KEY, blob BLOB)")
            for _ in 0..<1_500 {
                try db.execute(sql: "INSERT INTO padding (blob) VALUES (?)", arguments: [Data(count: 4_096)])
            }
            try db.execute(sql: "DELETE FROM padding WHERE id % 4 != 0")
        }
        try await store.checkpointWAL()
        return (store, path)
    }

    func testTheCompactionShrinksTheStoreWithItsTemporaryCopyBesideIt() async throws {
        let (store, path) = try await storeWithFreedPages()
        let before = try await store.registryWriter.read { db in try StoreContentDigest.tables(db, includeRowid: true) }
        let report = await CoreStorage.compact(store: store, path: path, syncRunning: false, policy: smallPolicy)
        XCTAssertEqual(report.outcome, .compacted, report.error ?? "")
        XCTAssertLessThan(report.fileBytesAfter, report.fileBytesBefore)
        let after = try await store.registryWriter.read { db in try StoreContentDigest.tables(db, includeRowid: true) }
        XCTAssertEqual(after, before)
        let directory = try await store.registryWriter.writeWithoutTransaction { db in
            try String.fetchOne(db, sql: "PRAGMA temp_store_directory")
        }
        XCTAssertEqual(directory, (path as NSString).deletingLastPathComponent,
                       "Android's SQLite has no temporary folder of its own; the store's folder is used")
    }

    func testAStrapHandingOverHistoryPutsTheCompactionOff() async throws {
        let (store, path) = try await storeWithFreedPages()
        let report = await CoreStorage.compact(store: store, path: path, syncRunning: true, policy: smallPolicy)
        XCTAssertEqual(report.outcome, .syncRunning)
        XCTAssertEqual(report.fileBytesAfter, 0)
    }

    /// The answer Kotlin reads: the outcome by name and the two sizes.
    func testTheAnswerCarriesTheOutcomeAndTheSizes() throws {
        let report = StoreCompaction.Report(outcome: .compacted, fileBytesBefore: 10, fileBytesAfter: 4,
                                            freeListBytes: 6, liveBytes: 4, diskFreeBytes: 100,
                                            walTruncated: true, seconds: 1.5, error: nil)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(CoreRead.json(report).utf8)) as? [String: Any])
        XCTAssertEqual(json["outcome"] as? String, "compacted")
        XCTAssertEqual(json["fileBytesBefore"] as? Int, 10)
        XCTAssertEqual(json["fileBytesAfter"] as? Int, 4)
    }
}
