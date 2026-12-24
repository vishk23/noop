import XCTest
import GRDB
import WhoopProtocol
@testable import WhoopStore

/// v114 (#85): the WHOOP 4.0 v24 per-second fields @35, @36, @19 and @86 are stored once a second instead of being
/// lost at the history ACK. The table exists, keys by (deviceId, ts), round-trips raw values including nil and 0,
/// is idempotent on a re-sync, is not a scoring input, and goes with a device's data on delete. Like every per-second
/// table, each table keeps the first ELIGIBLE row of a second; the storage footprint counts it and the timestamp heal
/// cleans it.
final class Whoop4AuxSampleTests: XCTestCase {
    private let rows = [
        Whoop4AuxSample(ts: 1_780_916_150, beatConfidence: 255, motionIntensity: 0.013276338577270508,
                        coarseTemp: 280, byte86: 0),
        Whoop4AuxSample(ts: 1_780_916_151, beatConfidence: 143, motionIntensity: 0.0, coarseTemp: 330, byte86: 97),
        Whoop4AuxSample(ts: 1_780_916_152, beatConfidence: 210, motionIntensity: nil, coarseTemp: nil, byte86: nil),
    ]

    func testV100CreatesTheTableKeyedByDeviceAndSecond() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("whoop4AuxSample"))
        let pk = try await store.primaryKeyColumns("whoop4AuxSample")
        XCTAssertEqual(pk, ["deviceId", "ts"])
    }

    /// A row a second on a WHOOP 4.0 is the volume the compact layout exists for (v100 to v113): the table is
    /// created `WITHOUT ROWID`, so its key is the table and no rowid or autoindex doubles it, and its inserts are
    /// counted like every other compact stream, so the storage footprint can read it.
    func testTheTableIsCreatedInTheCompactLayoutAndCounted() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.insert(Streams(whoop4Aux: rows), deviceId: "my-whoop")
        try await store.registryWriter.read { db in
            XCTAssertTrue(try CompactSampleLayout.isWithoutRowid(db, table: "whoop4AuxSample"))
            XCTAssertTrue(CompactSampleLayout.tables.contains("whoop4AuxSample"))
            let counted = try Int.fetchOne(db, sql: "SELECT \(CompactSampleLayout.frontierSQL("whoop4AuxSample"))")
            XCTAssertEqual(counted, 3)
        }
    }

    func testRoundTripIsRawAndIdempotent() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.insert(Streams(whoop4Aux: rows), deviceId: "my-whoop")
        _ = try await store.insert(Streams(whoop4Aux: rows.map {
            Whoop4AuxSample(ts: $0.ts, beatConfidence: 1, motionIntensity: 9, coarseTemp: 1, byte86: 1)
        }), deviceId: "my-whoop")   // a re-sync of the same seconds keeps the first-seen values
        let read = try await store.whoop4AuxSamples(deviceId: "my-whoop", from: 1_780_916_150, to: 1_780_916_152)
        XCTAssertEqual(read, rows)
        let other = try await store.whoop4AuxSamples(deviceId: "other", from: 0, to: .max)
        XCTAssertTrue(other.isEmpty)
    }

    func testAnAllAbsentSampleIsNotStored() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.insert(Streams(whoop4Aux: [Whoop4AuxSample(ts: 5)]), deviceId: "my-whoop")
        let read = try await store.whoop4AuxSamples(deviceId: "my-whoop", from: 0, to: 10)
        XCTAssertTrue(read.isEmpty)
    }

    func testItIsNotAScoringInput() async throws {
        let store = try await WhoopStore.inMemory()
        let before = try await store.analysisInputRevision(deviceId: "my-whoop", from: 1_780_900_000, to: 1_780_999_999)
        _ = try await store.insert(Streams(whoop4Aux: rows), deviceId: "my-whoop")
        let after = try await store.analysisInputRevision(deviceId: "my-whoop", from: 1_780_900_000, to: 1_780_999_999)
        XCTAssertEqual(before, after, "the aux fields alone must not mark a day for re-scoring")
        XCTAssertTrue(HostWriteTracker.silentTables.contains("whoop4AuxSample"))
    }

    func testDeletingADevicesDataClearsIt() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.insert(Streams(whoop4Aux: rows), deviceId: "my-whoop")
        try DeviceRegistryStore(dbQueue: store.registryWriter).deleteAllData(deviceId: "my-whoop")
        let read = try await store.whoop4AuxSamples(deviceId: "my-whoop", from: 0, to: .max)
        XCTAssertTrue(read.isEmpty)
    }

    /// About 4 % of WHOOP 4.0 v24 records share their integer second with the next one (two records, different
    /// subseconds). Like `hrSample` and every other per-second table, the first row offered for a second is kept;
    /// when both records carry HR, the second's aux row and HR row come from the same record.
    func testTwoRecordsInOneSecondKeepTheFirstLikeHR() async throws {
        let store = try await WhoopStore.inMemory()
        let first = Whoop4AuxSample(ts: 1_780_916_160, beatConfidence: 200, motionIntensity: 0.1, coarseTemp: 330,
                                    byte86: 0)
        let second = Whoop4AuxSample(ts: 1_780_916_160, beatConfidence: 120, motionIntensity: 0.4, coarseTemp: 331,
                                     byte86: 96)
        _ = try await store.insert(Streams(hr: [HRSample(ts: 1_780_916_160, bpm: 61),
                                                HRSample(ts: 1_780_916_160, bpm: 64)],
                                           whoop4Aux: [first, second]), deviceId: "my-whoop")
        let aux = try await store.whoop4AuxSamples(deviceId: "my-whoop", from: 1_780_916_160, to: 1_780_916_160)
        let hr = try await store.hrSamples(deviceId: "my-whoop", from: 1_780_916_160, to: 1_780_916_160, limit: 10)
        XCTAssertEqual(aux, [first])
        XCTAssertEqual(hr.map(\.bpm), [61])
    }

    func testTheStorageFootprintCountsIt() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.insert(Streams(whoop4Aux: rows), deviceId: "my-whoop")
        let counts = try await store.storageRowCounts()
        XCTAssertEqual(counts["whoop4Aux"], rows.count)
    }

    func testTheTimestampHealCleansIt() async throws {
        let store = try await WhoopStore.inMemory()
        let now = 1_750_000_000, good = now - 3600
        for ts in [good, 1_250_000_000, now + 30 * 86_400] {
            _ = try await store.insert(Streams(whoop4Aux: [Whoop4AuxSample(ts: ts, beatConfidence: 200)]),
                                       deviceId: "dev1")
        }
        _ = try await store.healImplausibleTimestamps(now: now, todayLocalDayKey: "2025-06-15")
        let left = try await store.whoop4AuxSamples(deviceId: "dev1", from: 0, to: .max)
        XCTAssertEqual(left.map(\.ts), [good])
    }

    /// History skips an HR of 0 but keeps that record's aux fields, so each table keeps its first ELIGIBLE row: when
    /// the first record of a second reads HR 0, the HR row comes from the second record and the aux row from the
    /// first (1 such second in 6,585 same-second pairs on one strap). This pins that the tables are not paired.
    func testAZeroHRFirstRecordSplitsTheSecondAcrossRecords() async throws {
        let store = try await WhoopStore.inMemory()
        let first = Whoop4AuxSample(ts: 1_780_916_170, beatConfidence: 40, motionIntensity: 0.2, coarseTemp: 329,
                                    byte86: 0)
        let second = Whoop4AuxSample(ts: 1_780_916_170, beatConfidence: 230, motionIntensity: 0.1, coarseTemp: 330,
                                     byte86: 0)
        // As `extractHistoricalStreams` emits the pair: no HR row for the first record (HR 0), one for the second.
        _ = try await store.insert(Streams(hr: [HRSample(ts: 1_780_916_170, bpm: 64)], whoop4Aux: [first, second]),
                                   deviceId: "my-whoop")
        let aux = try await store.whoop4AuxSamples(deviceId: "my-whoop", from: 1_780_916_170, to: 1_780_916_170)
        let hr = try await store.hrSamples(deviceId: "my-whoop", from: 1_780_916_170, to: 1_780_916_170, limit: 10)
        XCTAssertEqual(aux, [first])
        XCTAssertEqual(hr.map(\.bpm), [64])
    }
}
