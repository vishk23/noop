import Foundation
import WhoopStore
import StrandAnalytics

/// The wearer's own "going to sleep" and "I'm awake" taps as the bounds of a detected night (owner,
/// 2026-11-25). The strap cannot tell lying awake in bed from sleeping, so a tester's night began at 2 am
/// while they watched videos until 4; the detector also ends a night where the synced data ends. A tap is the
/// wearer saying when it was, which is input, not an estimate.
///
/// Only a mark INSIDE a night moves it, and only inward: a bedtime tap in its first half moves the start
/// later, a wake tap in its second half moves the end earlier. A tap outside every night, or one that would
/// leave less than an hour, changes nothing. The stored marks: `sleep_bedtime_ts` and `sleep_wake_ts`,
/// one per local day each, the value the tap's Unix time in seconds.
///
/// The marks bound the DETECTED night on every pass and never lock it (2026-12-11). They used to be written
/// as a hand correction, and a hand-corrected night is never detected again: a tester tapped "going to sleep"
/// at 04:09, the pass at 06:03 saw the night only as far as the strap had synced (05:33), and the night stayed
/// 78 minutes long while eleven hours of sleep arrived after it. Bounding each fresh detection instead lets
/// the night grow with the data, and lets a wake tap made later still apply.
public enum SleepMarkBounds {
    public static let bedtimeKey = "sleep_bedtime_ts"
    public static let wakeKey = "sleep_wake_ts"
    /// A night the marks would cut below this is left as detected.
    public static let minimumNightSeconds = 3_600

    /// The night's new bounds, or nil when the marks leave it as it is.
    public static func bounds(start: Int, end: Int, bedtimes: [Int], wakes: [Int]) -> (start: Int, end: Int)? {
        guard end > start else { return nil }
        let middle = start + (end - start) / 2
        let newStart = bedtimes.filter { $0 > start && $0 < middle }.max() ?? start
        let newEnd = wakes.filter { $0 > middle && $0 < end }.min() ?? end
        guard newStart != start || newEnd != end, newEnd - newStart >= minimumNightSeconds else { return nil }
        return (newStart, newEnd)
    }

    /// A detected session with the marks applied, or nil when they leave it as it is.
    ///
    /// The row keeps its detected key and stays a DETECTED row (`userEdited` false), so the next pass detects
    /// the night again and bounds it again: the start moves through `startTsAdjusted`, the end moves, and the
    /// stages are clipped to the new window, never invented. Only narrowing, so clipping is all it takes.
    public static func bounded(_ session: CachedSleepSession, bedtimes: [Int],
                               wakes: [Int]) -> CachedSleepSession? {
        guard !session.userEdited,
              let b = bounds(start: session.effectiveStartTs, end: session.endTs,
                             bedtimes: bedtimes, wakes: wakes) else { return nil }
        let stages = SleepWindowReclip.reclip(stagesJSON: session.stagesJSON,
                                              sessionStart: session.effectiveStartTs, oldEnd: session.endTs,
                                              newStart: b.start, newEnd: b.end) ?? session.stagesJSON
        return CachedSleepSession(startTs: session.startTs, endTs: b.end, efficiency: session.efficiency,
                                  restingHr: session.restingHr, avgHrv: session.avgHrv, stagesJSON: stages,
                                  userEdited: false,
                                  startTsAdjusted: b.start == session.startTs ? nil : b.start,
                                  stagingSparse: session.stagingSparse, deviceId: session.deviceId)
    }

    /// Whether a stored hand-corrected row was in fact written by the old mark path, so the one-time repair
    /// may hand it back to detection.
    ///
    /// The old path wrote the tap's own second as the start and kept the detected end. A hand correction is
    /// set in the minute picker, so its times fall on whole minutes. A row is the mark path's when its start
    /// is a stored bedtime tap to the second, the tap is not on a whole minute, and its end is neither on a
    /// whole minute nor a wake tap. A row the wearer later corrected by hand (a new end from the picker) is
    /// left alone, and a tap that happened to fall on a whole minute is left alone too: the repair only ever
    /// errs towards keeping a correction.
    public static func isMarkLocked(_ row: CachedSleepSession, bedtimes: Set<Int>, wakes: Set<Int>) -> Bool {
        guard row.userEdited, let start = row.startTsAdjusted, bedtimes.contains(start) else { return false }
        return start % 60 != 0 && row.endTs % 60 != 0 && !wakes.contains(row.endTs)
    }

    /// Cursor marking that the one-time repair of mark-locked nights ran. A repair of stored inputs with its
    /// own cursor (AGENT_RULES, "Analysis changes"): no recipe bump, nothing the wearer entered is rewritten.
    public static let repairCursor = "sleep.markLockRepair.v1"

    /// Hand every night the old mark path locked back to detection, once. Returns the nights released.
    ///
    /// Each released row is marked as a changed analysis input, so the next pass scores its day again: it
    /// detects the night, the marks bound it afresh, and the night grows to what the strap recorded. The
    /// cursor is written only after every release succeeded, so a failed run is retried by the next pass.
    @discardableResult
    public static func repairMarkLocks(store: WhoopStore, computedId: String, now: Int) async -> Int {
        guard (try? await store.cursor(repairCursor)) == nil else { return 0 }
        guard let rows = try? await store.sleepSessions(deviceId: computedId, from: 0, to: now, limit: Int.max)
        else { return 0 }
        let edited = rows.filter(\.userEdited)
        var released = 0
        if !edited.isEmpty {
            let firstDay = StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(
                (edited.map(\.startTs).min() ?? now) - 86_400)))
            let lastDay = StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(now)))
            let marks = await marks(store: store, fromDay: firstDay, toDay: lastDay)
            let bedtimes = Set(marks.bedtimes), wakes = Set(marks.wakes)
            for row in edited where isMarkLocked(row, bedtimes: bedtimes, wakes: wakes) {
                guard let n = try? await store.releaseSleepEdit(deviceId: computedId, startTs: row.startTs)
                else { return released }
                released += n
            }
        }
        try? await store.setCursor(repairCursor, now)
        return released
    }

    /// The marks stored for the days around [from, to], as Unix seconds.
    public static func marks(store: WhoopStore, fromDay: String, toDay: String) async -> (bedtimes: [Int], wakes: [Int]) {
        func read(_ key: String) async -> [Int] {
            ((try? await store.metricSeriesAnyDevice(key: key, from: fromDay, to: toDay)) ?? [])
                .compactMap { $0.value.isFinite && $0.value > 0 ? Int($0.value) : nil }
        }
        return (await read(bedtimeKey), await read(wakeKey))
    }
}
