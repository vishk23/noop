import Foundation
import ZIPFoundation
import WhoopStore

/// What NOOP knows about each backup in the folder: checked against its fingerprint, restored once into a
/// throwaway copy, not yet checked, or damaged (decision 2026-12-08). Both platforms keep this list through the
/// same code, in the core's defaults (`UserDefaults` on Apple, `CoreDefaults` on Android), and ask the same
/// questions of it: which state a file is in, which one is due for its weekly check, which is the newest one to
/// suggest when another turns out damaged, and when a run of failed backups should reach the bell.
///
/// A file is known by its name and size. A changed size is a different file and starts again as not checked;
/// a changed byte inside the same size is what the weekly check is for.
public enum BackupChecks {

    /// The four states the backup list shows.
    public enum State: String, Codable, Sendable, CaseIterable {
        /// Read back in full and matched against the fingerprint written with it.
        case checked
        /// Restored once into a throwaway copy that opened as a working store.
        case thoroughlyChecked
        /// No fingerprint (a backup from before 13.1, or from upstream), or no check has run yet.
        case notChecked
        /// Its contents are not what was saved, or a test restore failed on it.
        case damaged
    }

    /// One backup as the platform lists it.
    public struct File: Codable, Equatable, Sendable {
        public let name: String
        public let size: Int64
        /// False for a file a cloud client keeps only as a placeholder: the weekly check never downloads one.
        public let onDevice: Bool

        public init(name: String, size: Int64, onDevice: Bool = true) {
            self.name = name
            self.size = size
            self.onDevice = onDevice
        }
    }

    struct Record: Codable, Equatable {
        let name: String
        let size: Int64
        let state: State
        let checkedMs: Int64
    }

    static let ledgerKey = "backup.checks.ledger"
    static let failedAttemptsKey = "backup.checks.failedAttempts"

    /// How long a check holds before the weekly pass reads the file again.
    public static let recheckIntervalMs: Int64 = 7 * 24 * 60 * 60 * 1000

    // MARK: - The list

    /// The state of `file`: its own record when name and size still match, otherwise not checked.
    public static func state(of file: File, defaults: UserDefaults = .standard) -> State {
        record(of: file, in: load(defaults))?.state ?? .notChecked
    }

    /// Stores what a check of `file` found. A file that could not be read is no evidence either way, so
    /// `.unreadable` changes nothing. A fingerprint match keeps an earlier thorough check standing: the bytes the
    /// test restore proved are still the bytes in the file.
    public static func record(_ verdict: BackupArchive.ContentVerdict, for file: File, nowMs: Int64,
                              defaults: UserDefaults = .standard) {
        let state: State
        switch verdict {
        case .unreadable: return
        case .damaged: state = .damaged
        case .noFingerprint: state = .notChecked
        case .verified:
            state = self.state(of: file, defaults: defaults) == .thoroughlyChecked ? .thoroughlyChecked : .checked
        }
        store(state, for: file, nowMs: nowMs, defaults: defaults)
    }

    /// Stores what a test restore of `file` found. A check that could not run, for want of space or because
    /// the file could not be read, changes nothing.
    public static func recordThorough(_ result: ThoroughResult, for file: File, nowMs: Int64,
                              defaults: UserDefaults = .standard) {
        switch result {
        case .passed: store(.thoroughlyChecked, for: file, nowMs: nowMs, defaults: defaults)
        case .damaged: store(.damaged, for: file, nowMs: nowMs, defaults: defaults)
        case .needsSpace, .couldNotCheck: return
        }
    }

    /// The one file the weekly pass reads now, or nil: on the device, not already found damaged, and never
    /// checked or last checked a week or more ago. The longest-waiting first, so every file takes its turn.
    public static func dueForRecheck(_ files: [File], nowMs: Int64, defaults: UserDefaults = .standard) -> File? {
        let ledger = load(defaults)
        let due = files.compactMap { file -> (File, Int64)? in
            guard file.onDevice else { return nil }
            guard let record = record(of: file, in: ledger) else { return (file, Int64.min) }
            if record.state == .damaged { return nil }
            return nowMs - record.checkedMs >= recheckIntervalMs ? (file, record.checkedMs) : nil
        }
        return due.min { $0.1 < $1.1 }?.0
    }

    /// The newest backup that is checked or thoroughly checked, from a list ordered newest first: the one to
    /// suggest when the file someone picked is damaged.
    public static func newestUsable(_ newestFirst: [File], defaults: UserDefaults = .standard) -> File? {
        let ledger = load(defaults)
        return newestFirst.first { file in
            guard let state = record(of: file, in: ledger)?.state else { return false }
            return state == .checked || state == .thoroughlyChecked
        }
    }

    /// Drops the records of files no longer in the folder, so the list does not grow with every pruned backup.
    public static func keepOnly(_ files: [File], defaults: UserDefaults = .standard) {
        let names = Set(files.map(\.name))
        let ledger = load(defaults)
        let kept = ledger.filter { names.contains($0.name) }
        if kept.count != ledger.count { save(kept, defaults) }
    }

    // MARK: - Failed backups and the bell

    /// How a backup run into the folder ended.
    public enum RunOutcome: String, Sendable {
        case succeeded
        /// The file was written, read back and found damaged twice: two failed attempts in one run.
        case writeFailed
        /// The folder could not be reached: one failed attempt.
        case folderUnavailable
    }

    /// Counts the failed attempts in a row and answers whether the bell should speak now. A write that fails
    /// has already been tried twice (`BackupArchive.writeWithOneRetry`), so it rings at once; a folder that
    /// is out of reach rings the second time in a row. A success clears the count.
    @discardableResult
    public static func noteRun(_ outcome: RunOutcome, defaults: UserDefaults = .standard) -> Bool {
        let previous = defaults.integer(forKey: failedAttemptsKey)
        let next: Int
        switch outcome {
        case .succeeded: next = 0
        case .writeFailed: next = previous + 2
        case .folderUnavailable: next = previous + 1
        }
        defaults.set(next, forKey: failedAttemptsKey)
        return next >= 2
    }

    /// True while backups keep failing: the page's red mark, the same threshold as the bell.
    public static func isFailing(defaults: UserDefaults = .standard) -> Bool {
        defaults.integer(forKey: failedAttemptsKey) >= 2
    }

    // MARK: - Check thoroughly

    /// What a test restore found.
    public enum ThoroughResult: Equatable, Sendable {
        /// Restored into a throwaway copy that opened as a working store.
        case passed
        /// The file cannot be restored: its contents changed, or the restored copy did not hold up.
        case damaged
        /// Not started: this much free space is needed, in bytes, and is not there.
        case needsSpace(Int64)
        /// Not a verdict on the file: it could not be read, or it is a kind of backup this check cannot test.
        case couldNotCheck(String)
    }

    /// The free space a test restore of the backup at `url` takes while it runs: the database twice (unpacked,
    /// then copied into place), a tenth for the store's own working files and a fixed margin. Nil when the
    /// archive does not open.
    public static func spaceNeeded(forBackupAt url: URL) -> Int64? {
        guard let archive = try? Archive(url: url, accessMode: .read) else { return nil }
        let database = archive.first { ($0.path as NSString).lastPathComponent == BackupArchive.entryName }
        guard let database else { return nil }
        let bytes = Int64(clamping: database.uncompressedSize)
        return bytes * 2 + bytes / 10 + 64 * 1024 * 1024
    }

    /// Restores the backup at `url` into a throwaway folder under `scratchRoot`, opens it as a store (which
    /// runs this app's migrations over it) and removes it again. Never touches the live store. Refuses to
    /// start when `availableBytes` is below `spaceNeeded`.
    public static func thoroughCheck(at url: URL, scratchRoot: URL, availableBytes: Int64) async -> ThoroughResult {
        guard FileManager.default.isReadableFile(atPath: url.path) else { return .couldNotCheck("unreadable") }
        guard let needed = spaceNeeded(forBackupAt: url) else { return .damaged }
        guard availableBytes >= needed else { return .needsSpace(needed) }

        let fm = FileManager.default
        let directory = scratchRoot.appendingPathComponent("thorough-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: directory) }
        do { try fm.createDirectory(at: directory, withIntermediateDirectories: true) } catch {
            return .couldNotCheck("scratch")
        }
        let target = directory.appendingPathComponent(BackupArchive.entryName)
        let outcome = BackupArchive.restore(from: url, toDatabaseAt: target.path, scratchRoot: directory,
                                            allowOversize: true, applySettings: { _ in })
        switch outcome {
        case .imported:
            do {
                // Opening runs this app's migrations over the restored copy, as the next launch after a real
                // restore would; the store closes again when it goes out of scope here.
                _ = try await WhoopStore(path: target.path)
            } catch {
                return .damaged
            }
            return DatabaseIntegrity.quickCheckFailure(atPath: target.path) == nil ? .passed : .damaged
        case .tooLarge:
            return .couldNotCheck("tooLarge")
        case .failure(let failure):
            switch failure {
            case .archiveUnreadable, .noDatabaseEntry, .notSQLite, .damaged, .contentDamaged,
                 .postRestoreRolledBack, .postRestoreRemoved:
                return .damaged
            case .foreignBackup:
                return .couldNotCheck("foreignBackup")
            case .copyFailedKept(let why), .importFailed(let why):
                return .couldNotCheck(why)
            }
        }
    }

    // MARK: - Storage

    private static func record(of file: File, in ledger: [Record]) -> Record? {
        ledger.first { $0.name == file.name && $0.size == file.size }
    }

    private static func store(_ state: State, for file: File, nowMs: Int64, defaults: UserDefaults) {
        var ledger = load(defaults).filter { $0.name != file.name }
        ledger.append(Record(name: file.name, size: file.size, state: state, checkedMs: nowMs))
        save(ledger, defaults)
    }

    static func load(_ defaults: UserDefaults) -> [Record] {
        guard let data = defaults.data(forKey: ledgerKey) ?? defaults.string(forKey: ledgerKey).map({ Data($0.utf8) }),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        return records
    }

    private static func save(_ ledger: [Record], _ defaults: UserDefaults) {
        // A string, not data: the Android defaults file keeps strings as they are.
        guard let data = try? JSONEncoder().encode(ledger), let text = String(data: data, encoding: .utf8) else { return }
        defaults.set(text, forKey: ledgerKey)
    }
}
