import Foundation
import GRDB

/// How far the store's migrations have come in this process, for the screen that says so while a long one runs
/// (the WITHOUT ROWID copies of the raw streams took 566 s on a real store on an M1 Pro, longer on a phone).
///
/// The work is weighed in rows: a pending table copy weighs the rows it copies (`MAX(rowid)`, one index seek),
/// every other migration a token amount. Within one step the fraction moves on time at the speed the finished
/// steps showed (an assumed speed before the first one finishes), capped short of the step's end, so the bar
/// keeps moving through a ten-minute copy and never claims a step done before it is.
public struct StoreMigrationProgress: Sendable, Equatable {
    /// A migration run is under way.
    public internal(set) var migrating = false
    /// A store open has finished in this process (migrated or not): nothing more to wait for.
    public internal(set) var settled = false
    public internal(set) var totalWeight: Int64 = 0
    public internal(set) var doneWeight: Int64 = 0
    /// The weight of the step running now; zero between steps.
    public internal(set) var currentWeight: Int64 = 0
    public internal(set) var startedAt: Date?
    public internal(set) var stepStartedAt: Date?

    /// Rows a run must copy before it is worth a screen of its own: below this it is over before anyone reads it.
    public static let showThreshold: Int64 = 500_000
    /// Rows a second before the first step has finished, from the phone end of the measured range.
    static let assumedRowsPerSecond: Double = 50_000
    /// The weight of a migration that copies no table.
    static let smallStepWeight: Int64 = 1_000

    public init() {}

    /// Whether the run is long enough to show its progress.
    public var worthShowing: Bool { migrating && totalWeight >= Self.showThreshold }

    /// The share done at `now`, 0 to 1.
    public func fraction(now: Date) -> Double {
        guard totalWeight > 0 else { return migrating ? 0 : 1 }
        var done = Double(doneWeight)
        if let stepStartedAt, currentWeight > 0 {
            let spent = startedAt.map { stepStartedAt.timeIntervalSince($0) } ?? 0
            let rate = doneWeight > 0 && spent >= 1 ? Double(doneWeight) / spent : Self.assumedRowsPerSecond
            let guess = max(0, now.timeIntervalSince(stepStartedAt)) * rate
            done += min(guess, Double(currentWeight) * 0.95)
        }
        return min(1, max(0, done / Double(totalWeight)))
    }

    /// Whole percent at `now`, for a label.
    public func percent(now: Date) -> Int { Int((fraction(now: now) * 100).rounded(.down)) }
}

/// The process-wide progress of the store's migrations: written by the open gate, read by any screen on any thread.
public enum StoreMigrationStatus {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = StoreMigrationProgress()

    public static var current: StoreMigrationProgress {
        lock.lock(); defer { lock.unlock() }
        return state
    }

    static func update(_ change: (inout StoreMigrationProgress) -> Void) {
        lock.lock(); defer { lock.unlock() }
        change(&state)
    }

    /// Back to a fresh process, for tests.
    static func reset() { update { $0 = StoreMigrationProgress() } }

    /// Runs `migrator`'s pending migrations on `writer` one step at a time, reporting each. Steps only through
    /// migrations registered after the last applied one: GRDB stops the process when asked to migrate up to a
    /// migration that lies before one already applied, which a store carrying a renamed migration has. Pending
    /// migrations before that point run inside the first step, as `migrate(_:)` would run them.
    static func migrate(_ migrator: DatabaseMigrator, _ writer: some DatabaseWriter, now: () -> Date = Date.init) throws {
        let plan = try writer.read { db -> [(String, Int64)] in
            let applied = try migrator.appliedIdentifiers(db)
            let all = migrator.migrations
            let lastApplied = all.lastIndex(where: { applied.contains($0) }) ?? -1
            var steps: [(String, Int64)] = []
            var carried: Int64 = 0
            for (index, id) in all.enumerated() where !applied.contains(id) {
                let weight = try Self.weight(db, identifier: id)
                if index > lastApplied {
                    steps.append((id, weight + carried))
                    carried = 0
                } else {
                    carried += weight
                }
            }
            return steps
        }
        let start = now()
        update {
            $0.migrating = true
            $0.totalWeight = plan.reduce(0) { $0 + $1.1 }
            $0.doneWeight = 0
            $0.currentWeight = 0
            $0.startedAt = start
            $0.stepStartedAt = nil
        }
        defer { update { $0.migrating = false; $0.currentWeight = 0; $0.stepStartedAt = nil } }
        for (id, weight) in plan {
            let began = now()
            update { $0.currentWeight = weight; $0.stepStartedAt = began }
            try migrator.migrate(writer, upTo: id)
            update { $0.doneWeight += weight; $0.currentWeight = 0; $0.stepStartedAt = nil }
        }
        // Anything the plan could not step to (a store whose only pending migrations lie before an applied one).
        try migrator.migrate(writer)
    }

    /// Marks an open as finished, migrated or not.
    static func settle() { update { $0.settled = true } }

    /// The rows a migration copies: a pending table copy weighs its table's rows, anything else a token amount.
    static func weight(_ db: Database, identifier: String) throws -> Int64 {
        guard let range = identifier.range(of: "-compact-") else { return StoreMigrationProgress.smallStepWeight }
        let table = String(identifier[range.upperBound...])
        guard CompactSampleLayout.tables.contains(table), try db.tableExists(table),
              try !CompactSampleLayout.isWithoutRowid(db, table: table) else {
            return StoreMigrationProgress.smallStepWeight
        }
        let rows = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(rowid), 0) FROM \(table)") ?? 0
        return max(rows, StoreMigrationProgress.smallStepWeight)
    }
}
