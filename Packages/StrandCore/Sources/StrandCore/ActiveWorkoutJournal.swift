import Foundation
import WhoopProtocol
import StrandAnalytics

/// The durable shape of an in-flight manual workout (#529): the minimum needed to rebuild the app's running
/// workout after the OS killed the app, so the session can still be ended and saved.
///
/// The property names are the JSON keys of the snapshot older builds kept in `UserDefaults`, so that blob
/// still decodes with this type (`decodeLegacy`) when a workout is running across an update.
public struct ActiveWorkoutSnapshot: Codable, Equatable, Sendable {
    /// Workout start, as unix seconds.
    public var startSec: Int
    public var sport: String
    public var samples: [HRSample]
    public var avgHr: Int
    public var peakHr: Int
    public var liveStrain: Double
    /// Optional target profile zone for the haptic coach; optional so older snapshots still decode.
    public var targetZone: Int?
    /// The wearer's route choice for this session. Nil means an older snapshot.
    public var gpsEnabled: Bool?
    public var pausedAtSec: Int?
    public var pausedDurationSec: Int?
    public var workoutID: UUID?
    public var exactStart: Date?
    public var recording: WorkoutRecordingTimeline?
    public var exactPausedAt: Date?
    public var exactPausedDuration: Double?
    /// The strap the samples came from. Android tags each sample with it and restores them under it; nil on Apple
    /// and in snapshots written before the field existed.
    public var deviceId: String?

    public init(startSec: Int, sport: String, samples: [HRSample], avgHr: Int, peakHr: Int, liveStrain: Double,
                targetZone: Int? = nil, gpsEnabled: Bool? = nil, pausedAtSec: Int? = nil,
                pausedDurationSec: Int? = nil, workoutID: UUID? = nil, exactStart: Date? = nil,
                recording: WorkoutRecordingTimeline? = nil, exactPausedAt: Date? = nil,
                exactPausedDuration: Double? = nil, deviceId: String? = nil) {
        self.startSec = startSec
        self.sport = sport
        self.samples = samples
        self.avgHr = avgHr
        self.peakHr = peakHr
        self.liveStrain = liveStrain
        self.targetZone = targetZone
        self.gpsEnabled = gpsEnabled
        self.pausedAtSec = pausedAtSec
        self.pausedDurationSec = pausedDurationSec
        self.workoutID = workoutID
        self.exactStart = exactStart
        self.recording = recording
        self.exactPausedAt = exactPausedAt
        self.exactPausedDuration = exactPausedDuration
        self.deviceId = deviceId
    }

    /// The snapshot with every untrusted persisted value bound-checked, or nil when it cannot describe a
    /// running workout (a start at or before the epoch). Out-of-range heart-rate samples are dropped, derived
    /// stats are clamped and an invalid recording timeline is left out, so a damaged write is treated as no
    /// session or as a plainer one, never as a broken card.
    public func sanitized() -> ActiveWorkoutSnapshot? {
        guard startSec > 0 else { return nil }
        return ActiveWorkoutSnapshot(
            startSec: startSec,
            sport: sport,
            samples: samples.filter { $0.ts > 0 && (1...300).contains($0.bpm) },
            avgHr: max(0, avgHr),
            peakHr: max(0, peakHr),
            liveStrain: liveStrain.isFinite ? max(0, liveStrain) : 0,
            targetZone: targetZone.flatMap { (1...5).contains($0) ? $0 : nil },
            gpsEnabled: gpsEnabled,
            pausedAtSec: pausedAtSec.flatMap { $0 > 0 ? $0 : nil },
            pausedDurationSec: pausedDurationSec.map { max(0, $0) },
            workoutID: workoutID,
            exactStart: exactStart,
            recording: recording.flatMap { $0.isValid ? $0 : nil },
            exactPausedAt: exactPausedAt,
            exactPausedDuration: exactPausedDuration.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
            deviceId: deviceId.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// Encodes the snapshot as one JSON blob, the form older builds wrote into `UserDefaults`.
    public static func encodeLegacy(_ snapshot: ActiveWorkoutSnapshot) -> Data? {
        try? JSONEncoder().encode(snapshot)
    }

    /// Decodes a JSON blob written by an older build, bound-checked. Nil for nil, empty or garbage input.
    public static func decodeLegacy(_ data: Data?) -> ActiveWorkoutSnapshot? {
        guard let data, !data.isEmpty,
              let raw = try? JSONDecoder().decode(ActiveWorkoutSnapshot.self, from: data) else { return nil }
        return raw.sanitized()
    }

    /// The identity that ties journaled samples to their workout. Two snapshots of one session share it, so
    /// rewriting the files in either order never pairs a header with another session's samples.
    var journalSession: String {
        workoutID.map { "id-\($0.uuidString)" } ?? "start-\(startSec)"
    }
}

/// File storage for the running workout's snapshot (#529), replacing one `UserDefaults` blob that was
/// rewritten whole every few seconds and grew with the session.
///
/// Two files in the directory the caller supplies:
/// - `workout.json`, the header: the snapshot without its heart-rate samples and without the recording
///   timeline's readings. It stays small for the whole session and is replaced atomically (written to a
///   temporary file, then renamed), so a kill leaves the old or the new header, never a torn one.
/// - `workout-hr.log`, an append-only log of JSON lines. The first line names the session; each further line
///   is one heart-rate sample or one timeline reading. A store appends only what is new since the last store,
///   so its cost does not grow with the session.
///
/// Crash safety: a store appends to the log first and replaces the header second, so a kill at any point
/// leaves a header and a log whose complete lines belong to it. A kill in the middle of an append leaves at
/// most one partial last line, which `parseLog` skips because it is not a whole JSON record. The first store
/// in a process (and any store after a failed write) rewrites both files in full instead of appending:
/// header first, then the log through a temporary file and a rename. That drops a partial line left by an
/// earlier kill, so a later append can never glue a new record onto it. The files carry the same session,
/// so a header and log from two different moments of one workout still pair up, and a log left from another
/// workout is ignored.
///
/// No fsync per store: the guarantee is for the app being killed, and data handed to the kernel survives
/// that. `UserDefaults` did not sync to disk on every write either.
public final class ActiveWorkoutJournal: @unchecked Sendable {

    /// What the last store in this process wrote, so the next one can append only what is new.
    struct WrittenState: Equatable {
        var session: String
        var samples: Int
        var lastSample: HRSample?
        var readings: Int
        var lastReading: WorkoutRecordingTimeline.Reading?
    }

    /// How a store reaches the files.
    enum WritePlan: Equatable {
        /// Rewrite header and log in full.
        case full
        /// Append samples and readings from these indices on, then replace the header.
        case append(samplesFrom: Int, readingsFrom: Int)
    }

    /// What to do with a snapshot an older build left in `UserDefaults`.
    public enum LegacyMigration: Equatable {
        /// No legacy snapshot.
        case none
        /// The journal holds no workout: write the legacy snapshot into it, then remove the legacy key.
        case adopt
        /// The journal already holds the running workout (newer than the key), or the key does not decode:
        /// remove the key only.
        case discardLegacy
    }

    /// The header and log, read back together.
    struct Header: Codable {
        var version: Int
        var session: String
        var snapshot: ActiveWorkoutSnapshot
    }

    /// One line of the log. Exactly one field is set.
    struct LogLine: Codable {
        var session: String?
        var s: HRSample?
        var r: WorkoutRecordingTimeline.Reading?
    }

    static let headerVersion = 1
    public static let headerFileName = "workout.json"
    public static let logFileName = "workout-hr.log"

    public let directory: URL
    var headerURL: URL { directory.appendingPathComponent(Self.headerFileName) }
    var logURL: URL { directory.appendingPathComponent(Self.logFileName) }

    private let lock = NSLock()
    private var written: WrittenState?

    public init(directory: URL) {
        self.directory = directory
    }

    // MARK: - Pure parts

    /// Whether the next store can append to what this process wrote last, or must rewrite both files.
    static func plan(after written: WrittenState?, for snapshot: ActiveWorkoutSnapshot) -> WritePlan {
        guard let written, written.session == snapshot.journalSession else { return .full }
        let samples = snapshot.samples
        let readings = snapshot.recording?.readings ?? []
        // Append only when what was written is still the unchanged start of the session's lists.
        guard samples.count >= written.samples, readings.count >= written.readings,
              written.samples == 0 || samples[written.samples - 1] == written.lastSample,
              written.readings == 0 || readings[written.readings - 1] == written.lastReading else { return .full }
        return .append(samplesFrom: written.samples, readingsFrom: written.readings)
    }

    /// What a store of `snapshot` leaves written.
    static func state(after snapshot: ActiveWorkoutSnapshot) -> WrittenState {
        let readings = snapshot.recording?.readings ?? []
        return WrittenState(session: snapshot.journalSession, samples: snapshot.samples.count,
                            lastSample: snapshot.samples.last, readings: readings.count,
                            lastReading: readings.last)
    }

    /// The header bytes: the snapshot without the parts the log carries.
    static func encodeHeader(_ snapshot: ActiveWorkoutSnapshot) throws -> Data {
        var bare = snapshot
        bare.samples = []
        bare.recording = snapshot.recording?.withoutReadings
        return try JSONEncoder().encode(Header(version: headerVersion, session: snapshot.journalSession,
                                               snapshot: bare))
    }

    /// Log lines, each ending in a newline, for the given samples and readings.
    static func encodeLines(session: String?, samples: ArraySlice<HRSample>,
                            readings: ArraySlice<WorkoutRecordingTimeline.Reading>) throws -> Data {
        let encoder = JSONEncoder()
        var data = Data()
        func line(_ value: LogLine) throws {
            data.append(try encoder.encode(value))
            data.append(0x0A)
        }
        if let session { try line(LogLine(session: session)) }
        for sample in samples { try line(LogLine(s: sample)) }
        for reading in readings { try line(LogLine(r: reading)) }
        return data
    }

    /// The samples and readings the log holds for `session`, in written order. A log naming another
    /// session (or none) holds nothing for it. Lines that are not one whole JSON record, such as a last line
    /// cut off by a kill or bytes a crash left behind, are skipped; every complete line is kept.
    static func parseLog(_ data: Data, session: String)
        -> (samples: [HRSample], readings: [WorkoutRecordingTimeline.Reading]) {
        let decoder = JSONDecoder()
        var samples: [HRSample] = []
        var readings: [WorkoutRecordingTimeline.Reading] = []
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)[...]
        // The first line names the session. It is written whole with the file (never appended), so a log
        // that does not start with this session's name belongs to something else.
        guard let first = lines.popFirst(),
              let named = try? decoder.decode(LogLine.self, from: Data(first)),
              named.session == session else { return ([], []) }
        for line in lines {
            guard let record = try? decoder.decode(LogLine.self, from: Data(line)) else { continue }
            if let sample = record.s { samples.append(sample) }
            if let reading = record.r { readings.append(reading) }
        }
        return (samples, readings)
    }

    /// Joins a header and its log back into one bound-checked snapshot.
    static func assemble(header: Data, log: Data?) -> ActiveWorkoutSnapshot? {
        guard let decoded = try? JSONDecoder().decode(Header.self, from: header),
              decoded.version == headerVersion else { return nil }
        let parsed: (samples: [HRSample], readings: [WorkoutRecordingTimeline.Reading]) =
            log.map { parseLog($0, session: decoded.session) } ?? ([], [])
        var snapshot = decoded.snapshot
        snapshot.samples = parsed.samples
        if var recording = snapshot.recording {
            recording.restoreReadings(parsed.readings)
            snapshot.recording = recording
        }
        return snapshot.sanitized()
    }

    /// What to do with an older build's `UserDefaults` snapshot, given whether the journal holds a workout.
    public static func migrationDecision(journalHasWorkout: Bool, legacy: Data?) -> LegacyMigration {
        guard let legacy, !legacy.isEmpty else { return .none }
        if journalHasWorkout { return .discardLegacy }
        return ActiveWorkoutSnapshot.decodeLegacy(legacy) == nil ? .discardLegacy : .adopt
    }

    // MARK: - Files

    /// Persists the running workout. Appends what is new since the last store when it can, otherwise
    /// rewrites both files. A failed write is not reported: the next store then rewrites in full.
    public func store(_ snapshot: ActiveWorkoutSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        try? write(snapshot)
    }

    /// Reads back the running workout, or nil when none is stored or the header is unreadable.
    public func load() -> ActiveWorkoutSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return read()
    }

    /// Reads back the running workout, first moving an older build's `UserDefaults` snapshot into the journal.
    /// `removeLegacy` says whether the caller may now delete the legacy key: only once the journal holds the
    /// workout (or the key is useless), so a kill or a failed write in between never loses it.
    public func load(migratingLegacy legacy: Data?) -> (snapshot: ActiveWorkoutSnapshot?, removeLegacy: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let current = read()
        switch Self.migrationDecision(journalHasWorkout: current != nil, legacy: legacy) {
        case .none:
            return (current, false)
        case .discardLegacy:
            return (current, true)
        case .adopt:
            guard let adopted = ActiveWorkoutSnapshot.decodeLegacy(legacy) else { return (current, true) }
            do {
                written = nil
                try write(adopted)
                return (read() ?? adopted, true)
            } catch {
                return (adopted, false)
            }
        }
    }

    /// Deletes the running workout's files, the instant a session ends (saved or discarded). The header goes
    /// first, so a kill in between leaves a log no load will read.
    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        written = nil
        try? FileManager.default.removeItem(at: headerURL)
        try? FileManager.default.removeItem(at: logURL)
    }

    private func read() -> ActiveWorkoutSnapshot? {
        guard let header = try? Data(contentsOf: headerURL) else { return nil }
        return Self.assemble(header: header, log: try? Data(contentsOf: logURL))
    }

    private func write(_ snapshot: ActiveWorkoutSnapshot) throws {
        let plan = Self.plan(after: written, for: snapshot)
        // Until this write completes, nothing is known about the files: a failure leaves the next store a
        // full rewrite.
        written = nil
        let header = try Self.encodeHeader(snapshot)
        let readings = snapshot.recording?.readings ?? []
        switch plan {
        case .full:
            try prepareDirectory()
            try header.write(to: headerURL, options: .atomic)
            let log = try Self.encodeLines(session: snapshot.journalSession, samples: snapshot.samples[...],
                                           readings: readings[...])
            try log.write(to: logURL, options: .atomic)
        case .append(let samplesFrom, let readingsFrom):
            let lines = try Self.encodeLines(session: nil, samples: snapshot.samples[samplesFrom...],
                                             readings: readings[readingsFrom...])
            if !lines.isEmpty {
                let handle = try FileHandle(forWritingTo: logURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: lines)
            }
            try header.write(to: headerURL, options: .atomic)
        }
        written = Self.state(after: snapshot)
    }

    /// Creates the directory on first use, excluded from device backups: the files only ever describe a
    /// workout that is still running.
    private func prepareDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
        #endif
    }
}
