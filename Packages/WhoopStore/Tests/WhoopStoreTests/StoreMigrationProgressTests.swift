import XCTest
import GRDB
@testable import WhoopStore

/// The progress the open gate reports while it migrates (`StoreMigrationStatus`), for the screen that shows it.
final class StoreMigrationProgressTests: XCTestCase {
    override func setUp() { StoreMigrationStatus.reset() }
    override func tearDown() { StoreMigrationStatus.reset() }

    // MARK: - The fraction

    func testFractionBeforeTheFirstStepFinishesMovesAtTheAssumedSpeedAndStopsShortOfTheStep() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = 1_000_000
        p.currentWeight = 1_000_000
        p.startedAt = t0
        p.stepStartedAt = t0
        XCTAssertEqual(p.fraction(now: t0), 0, accuracy: 1e-9)
        XCTAssertEqual(p.fraction(now: t0.addingTimeInterval(4)), 0.2, accuracy: 1e-9)   // 4 s at 50 000 rows/s
        XCTAssertEqual(p.fraction(now: t0.addingTimeInterval(3_600)), 0.95, accuracy: 1e-9)
    }

    func testFractionWithinALaterStepUsesTheSpeedOfTheStepsDone() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = 2_000_000
        p.doneWeight = 1_000_000                      // took 100 s: 10 000 rows/s
        p.currentWeight = 1_000_000
        p.startedAt = t0
        p.stepStartedAt = t0.addingTimeInterval(100)
        XCTAssertEqual(p.fraction(now: t0.addingTimeInterval(150)), 0.75, accuracy: 1e-9)
        XCTAssertEqual(p.percent(now: t0.addingTimeInterval(150)), 75)
    }

    func testAStepDoneNeverReadsLessThanItsGuessDid() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = 1_000_000
        p.currentWeight = 500_000
        p.startedAt = t0
        p.stepStartedAt = t0
        let during = p.fraction(now: t0.addingTimeInterval(3_600))
        p.doneWeight = 500_000
        p.currentWeight = 0
        p.stepStartedAt = nil
        XCTAssertGreaterThanOrEqual(p.fraction(now: t0.addingTimeInterval(3_601)), during)
    }

    func testOnlyARunWithManyRowsIsWorthAScreen() {
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = StoreMigrationProgress.showThreshold - 1
        XCTAssertFalse(p.worthShowing)
        p.totalWeight = StoreMigrationProgress.showThreshold
        XCTAssertTrue(p.worthShowing)
        p.migrating = false
        XCTAssertFalse(p.worthShowing)
    }

    // MARK: - The stepped run

    private func storeBeforeCompaction(stepRows: Int) throws -> DatabaseQueue {
        let db = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(db, upTo: "v99-workout-recording-follows-key")
        try db.write { db in
            let columns = try Row.fetchAll(db, sql: "SELECT name FROM pragma_table_info('stepSample') ORDER BY cid")
                .map { $0["name"] as String }
            let list = columns.map { "\"\($0)\"" }.joined(separator: ", ")
            let marks = Array(repeating: "?", count: columns.count).joined(separator: ", ")
            let statement = try db.makeStatement(sql: "INSERT INTO stepSample (\(list)) VALUES (\(marks))")
            for i in 0..<stepRows {
                let values: [DatabaseValueConvertible] = columns.map { $0 == "deviceId" ? "dev" as DatabaseValueConvertible : ($0 == "ts" ? i : 0) }
                try statement.execute(arguments: StatementArguments(values))
            }
        }
        return db
    }

    func testARunWeighsEachTableCopyByItsRowsAndEndsComplete() throws {
        let db = try storeBeforeCompaction(stepRows: 2_000)
        let migrator = WhoopStore.makeMigrator()
        let stepWeight = try db.read { try StoreMigrationStatus.weight($0, identifier: "v103-compact-stepSample") }
        XCTAssertEqual(stepWeight, 2_000)
        var clock = Date(timeIntervalSince1970: 0)
        try StoreMigrationStatus.migrate(migrator, db, now: { clock = clock.addingTimeInterval(1); return clock })

        let p = StoreMigrationStatus.current
        XCTAssertFalse(p.migrating)
        XCTAssertGreaterThanOrEqual(p.totalWeight, 2_000)
        XCTAssertEqual(p.doneWeight, p.totalWeight)
        XCTAssertEqual(p.fraction(now: clock), 1, accuracy: 1e-9)
        XCTAssertTrue(try db.read { try migrator.hasCompletedMigrations($0) })
        XCTAssertEqual(try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM stepSample") }, 2_000)
    }

    func testATableAlreadyConvertedWeighsLittle() throws {
        let db = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(db)
        let weight = try db.read { try StoreMigrationStatus.weight($0, identifier: "v103-compact-stepSample") }
        XCTAssertEqual(weight, StoreMigrationProgress.smallStepWeight)
        XCTAssertEqual(try db.read { try StoreMigrationStatus.weight($0, identifier: "v104-journal-merge") },
                       StoreMigrationProgress.smallStepWeight)
    }

    /// A store that carries a later migration while an earlier one is missing (a renamed migration) must not be
    /// stepped to that earlier one: GRDB stops the process when asked to migrate up to it.
    func testAStoreWithAGapBeforeAnAppliedMigrationMigratesWithoutStoppingTheProcess() throws {
        let db = try DatabaseQueue()
        let migrator = WhoopStore.makeMigrator()
        try migrator.migrate(db)
        try db.write { try $0.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v104-journal-merge'") }
        XCTAssertFalse(try db.read { try migrator.hasCompletedMigrations($0) })

        try StoreMigrationStatus.migrate(migrator, db)

        XCTAssertTrue(try db.read { try migrator.hasCompletedMigrations($0) })
        XCTAssertFalse(StoreMigrationStatus.current.migrating)
    }

    func testAGapAndNewerMigrationsRunTheGapInsideTheFirstStep() throws {
        let db = try storeBeforeCompaction(stepRows: 10)
        try db.write { db in
            // v101 already ran (under a name it later kept) while v100 did not: v100 lies before an applied one.
            try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v101-compact-v18AuxSample')")
        }
        let migrator = WhoopStore.makeMigrator()
        try StoreMigrationStatus.migrate(migrator, db)
        XCTAssertTrue(try db.read { try migrator.hasCompletedMigrations($0) })
    }

    func testAFileOpenSettlesTheStatus() async throws {
        let path = NSTemporaryDirectory() + "whoopstore-progress-\(UUID().uuidString).sqlite"
        defer { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + s) } }
        XCTAssertFalse(StoreMigrationStatus.current.settled)
        _ = try await WhoopStore(path: path)
        let p = StoreMigrationStatus.current
        XCTAssertTrue(p.settled)
        XCTAssertFalse(p.migrating)
    }
}
