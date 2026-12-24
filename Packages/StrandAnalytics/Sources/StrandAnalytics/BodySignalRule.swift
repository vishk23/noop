import Foundation
import WhoopStore

/// The body signals the messages page tells on their own (messages page plan B2), beside the illness heads-up: a
/// resting heart rate above the wearer's usual on most of the last four nights, and a skin temperature above it on
/// the last two. One family, one at a time, with one shared pause, so the page never turns into a list of worries.
///
/// - Silent while the illness heads-up is raised: it reads the same signals together and says more.
/// - Silent in the second half of a known cycle, when both rise for reasons of their own.
/// - Silent without a trusted resting-HR baseline (no alarm from a baseline still forming), and on old data: only a
///   newest night from today or yesterday counts.
/// - After one message, the family waits `pauseDays` before it may raise a new one.
///
/// Each night is held against the same bar the illness reading uses (`IllnessSignalEngine.signalZThreshold`), on the
/// baseline folded over the nights before the four read, so a run of high nights cannot lift its own bar.
public enum BodySignalRule {
    public enum Finding: Equatable, Sendable {
        /// `nights` of the last four above the usual, the newest among them, by about `bpm`.
        case restingHRUp(nights: Int, bpm: Int)
        /// The last two nights above the usual skin temperature.
        case skinTempUp
    }

    public static let recentNights = 4
    public static let elevatedNights = 3
    /// The wrist deviation (°C) a night must reach: twice the personal spread the illness reading uses.
    public static let skinTempBarC = 0.6
    public static let pauseDays = 7
    /// Where both phones keep the day the family last raised a message ("yyyy-MM-dd").
    public static let lastDayKey = "messages.bodyLastDay"

    /// `days` oldest first; `today` and `lastRaisedDay` as "yyyy-MM-dd".
    public static func evaluate(_ days: [DailyMetric], today: String, illnessRaised: Bool, cycleSecondHalf: Bool,
                                lastRaisedDay: String?) -> Finding? {
        guard !illnessRaised, !cycleSecondHalf, let newest = days.last,
              let age = dayDistance(newest.day, today), age >= 0, age <= 1 else { return nil }
        if let last = lastRaisedDay, last != today, let since = dayDistance(last, today), since < pauseDays {
            return nil
        }
        if let rhr = restingHR(days) { return rhr }
        let lastTwo = days.suffix(2).compactMap(\.skinTempDevC)
        if lastTwo.count == 2, lastTwo.allSatisfy({ $0 >= skinTempBarC }) { return .skinTempUp }
        return nil
    }

    static func restingHR(_ days: [DailyMetric]) -> Finding? {
        guard days.count > recentNights, let cfg = Baselines.metricCfg["resting_hr"] else { return nil }
        let recent = days.suffix(recentNights)
        let base = Array(days.dropLast(recentNights).suffix(28))
        let state = Baselines.foldHistory(base.map { $0.restingHr.map(Double.init) }, cfg: cfg)
        guard state.trusted else { return nil }
        let deviations = recent.map { day in day.restingHr.map { Baselines.deviation(Double($0), state: state) } }
        let high = deviations.compactMap { $0 }.filter { $0.z >= IllnessSignalEngine.signalZThreshold }
        guard high.count >= elevatedNights, let newest = deviations.last ?? nil,
              newest.z >= IllnessSignalEngine.signalZThreshold else { return nil }
        let bpm = Int((high.map(\.delta).reduce(0, +) / Double(high.count)).rounded())
        return .restingHRUp(nights: high.count, bpm: bpm)
    }

    /// Whole days from `a` to `b` ("yyyy-MM-dd"), nil for a malformed key.
    static func dayDistance(_ a: String, _ b: String) -> Int? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let da = f.date(from: a), let db = f.date(from: b) else { return nil }
        return Int((db.timeIntervalSince(da) / 86_400).rounded())
    }
}
