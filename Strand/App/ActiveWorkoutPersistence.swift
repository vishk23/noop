import Foundation
import StrandCore

/// Durable persistence for an in-flight, manually-started workout (#529).
///
/// A manual workout used to live ONLY in `AppModel.activeWorkout` (in memory), so if iOS killed the app
/// mid-session (a backgrounded phone under memory pressure) the whole session was lost and could never be
/// ended + saved. The snapshot (start time, sport, the accumulated HR samples, running stats and the
/// recording timeline) is stored on start, every few seconds while samples arrive, on pause and on
/// backgrounding, and read back on launch so an interrupted session can still be ended and saved. A
/// distance workout's route is journaled separately by `ActiveRouteJournal`.
///
/// The storage is `ActiveWorkoutJournal` in StrandCore: a small header replaced atomically plus an
/// append-only sample log in Application Support, so a store costs the same an hour into a session as in
/// its first minute. Older builds rewrote one growing `UserDefaults` blob instead (waking every
/// `@AppStorage` reader each time); a snapshot still under that key is moved into the journal on the
/// first load and the key removed once the journal holds it.
enum ActiveWorkoutPersistence {

    /// The durable shape of an in-flight manual workout, shared with the core.
    typealias Snapshot = ActiveWorkoutSnapshot

    /// The `UserDefaults` key older builds kept the snapshot under. Only read to migrate, and removed.
    static let defaultsKey = "noop.activeWorkout"

    /// The journal's folder, beside the route journal and the pending completion in `ActiveSession`.
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("ActiveSession", isDirectory: true)
            .appendingPathComponent("workout", isDirectory: true)
    }

    /// The one journal the app writes through, so appends follow each other within a process.
    static let journal = ActiveWorkoutJournal(directory: defaultDirectory)

    /// Encode a snapshot in the older single-blob form (kept for tests and the legacy key's shape).
    static func encode(_ snapshot: Snapshot) -> Data? {
        ActiveWorkoutSnapshot.encodeLegacy(snapshot)
    }

    /// Decode a single-blob snapshot, bound-checked; nil for nil, garbage or an implausible start.
    static func decode(_ data: Data?) -> Snapshot? {
        ActiveWorkoutSnapshot.decodeLegacy(data)
    }

    /// Persist the snapshot. Appends only the samples new since the last store; called on start, every
    /// few seconds of samples, on pause and on backgrounding.
    static func store(_ snapshot: Snapshot, in journal: ActiveWorkoutJournal = ActiveWorkoutPersistence.journal) {
        journal.store(snapshot)
    }

    /// Read back the running workout, or nil if none is stored (or it was corrupt). Moves a snapshot an
    /// older build left in `UserDefaults` into the journal first, and removes the key only once it is safe.
    static func load(from journal: ActiveWorkoutJournal = ActiveWorkoutPersistence.journal,
                     legacy defaults: UserDefaults = .standard) -> Snapshot? {
        let result = journal.load(migratingLegacy: defaults.data(forKey: defaultsKey))
        if result.removeLegacy { defaults.removeObject(forKey: defaultsKey) }
        return result.snapshot
    }

    /// Clear the snapshot, called the instant a session ends (saved or discarded).
    static func clear(from journal: ActiveWorkoutJournal = ActiveWorkoutPersistence.journal,
                      legacy defaults: UserDefaults = .standard) {
        journal.clear()
        defaults.removeObject(forKey: defaultsKey)
    }
}

/// Last per-session target selection. `nil` is deliberately the fresh-install default, so adding the
/// coach never makes an existing workout start buzzing without an explicit choice.
enum ZoneTrainingPrefs {
    static let lastTargetZoneKey = "zoneTraining.lastTargetZone"

    static func lastTargetZone(_ defaults: UserDefaults = .standard) -> Int? {
        guard let value = defaults.object(forKey: lastTargetZoneKey) as? Int,
              (1...5).contains(value) else { return nil }
        return value
    }

    static func setLastTargetZone(_ zone: Int?, _ defaults: UserDefaults = .standard) {
        if let zone, (1...5).contains(zone) {
            defaults.set(zone, forKey: lastTargetZoneKey)
        } else {
            defaults.removeObject(forKey: lastTargetZoneKey)
        }
    }
}
