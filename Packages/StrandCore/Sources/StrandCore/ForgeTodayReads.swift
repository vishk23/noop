import Foundation
import WhoopStore

/// The windows the Forge Today page reads, one read per kind, and the narrower windows cut from it (code-health
/// report 2026-12-08, item 5). The page used to read workouts for three days and again for four months, weigh-ins
/// for three days and again for two months, and every ECG reading ever saved for a three-day filter. Each cut here
/// equals what the narrower read returned, bound for bound, so the page shows the same values.
///
/// Analysis migration required: no. Which rows a screen reads, not what any stored value means.
public enum ForgeTodayReads {
    /// Days of workouts read: a sport's usual Effort looks back four months.
    public static let workoutDays = 120
    /// Days of weigh-ins read: the last weigh-in is looked for over two months.
    public static let weightDays = 60

    /// The workouts a `days`-long read taken at `now` returns, cut from a longer read taken at the same moment: rows
    /// starting in `[now − days · 86 400, now + 86 400]`, the clock truncated to whole seconds as the read truncates
    /// it. The order of `rows` is kept.
    public static func workouts(_ rows: [WorkoutRow], lastDays days: Int, now: Date) -> [WorkoutRow] {
        let nowS = Int(now.timeIntervalSince1970)
        let lo = nowS - days * 86_400, hi = nowS + 86_400
        return rows.filter { $0.startTs >= lo && $0.startTs <= hi }
    }

    /// Each sport's usual Effort: the median of its sessions that carry an Effort, for sports with at least
    /// `minimumSessions` of them.
    public static func usualEffort(_ rows: [WorkoutRow], minimumSessions: Int = 3) -> [String: Double] {
        var out: [String: Double] = [:]
        for (sport, group) in Dictionary(grouping: rows.filter { $0.strain != nil }, by: \.sport)
        where group.count >= minimumSessions {
            let xs = group.compactMap(\.strain).sorted()
            out[sport] = xs.count % 2 == 1 ? xs[xs.count / 2] : (xs[xs.count / 2 - 1] + xs[xs.count / 2]) / 2
        }
        return out
    }

    /// The weigh-ins a `days`-long read taken at `now` returns, cut from a longer one: entries on the day keys from
    /// the key of `now − days · 86 400` to the key of `now + 86 400`, both in `timeZone`. The merge of NOOP weigh-ins
    /// over Apple Health days works day by day, so cutting the merged long read equals merging the short one.
    public static func weights(_ entries: [WeightEntry], lastDays days: Int, now: Date,
                               timeZone: TimeZone = .current) -> [WeightEntry] {
        let from = dayKey(now.addingTimeInterval(-Double(days) * 86_400), timeZone)
        let to = dayKey(now.addingTimeInterval(86_400), timeZone)
        return entries.filter { $0.day >= from && $0.day <= to }
    }

    /// The newest weigh-in day of the read. The short read lies inside the long one and reaches the same last day,
    /// so this is the newest day of the short read whenever it has one, and the long read's otherwise.
    public static func lastWeighDay(_ entries: [WeightEntry]) -> String? { entries.map(\.day).max() }

    /// The first whole second a reading's end may have for the page to keep it: the page kept readings that ended
    /// at or after `now − days · 86 400`.
    public static func ecgEndLowerBound(lastDays days: Int, now: Date) -> Int {
        Int((now.timeIntervalSince1970 - Double(days) * 86_400).rounded(.up))
    }

    private static func dayKey(_ date: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
