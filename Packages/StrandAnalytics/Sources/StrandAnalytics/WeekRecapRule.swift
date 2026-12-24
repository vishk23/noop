import Foundation

/// The weekly review on the first day of the week (messages page plan, B5): last week's sleep, Charge and steps, each
/// an average over the days that have one, beside the week before. Pure: the caller hands in the stored daily rows and
/// today's day key. A figure needs four days with a value in its week, a comparison four in the week before too, and
/// the review needs two figures; otherwise there is nothing worth a message. Analysis migration required: no.
public enum WeekRecapRule {
    public struct Day: Sendable {
        public let day: String
        public let sleepMin: Double?, charge: Double?, steps: Double?
        public init(day: String, sleepMin: Double?, charge: Double?, steps: Double?) {
            self.day = day; self.sleepMin = sleepMin; self.charge = charge; self.steps = steps
        }
    }

    public struct Finding: Equatable, Sendable {
        /// The first day of the week reviewed.
        public let weekStart: String
        /// The figures under fixed keys (`sleepMin`, `charge`, `steps`, and each with `Delta` when the week before had
        /// enough days), the only numbers the words may use.
        public let numbers: [String: Double]
    }

    /// Whether the review also goes out as a notification: off unless the wearer switches it on, on both phones.
    public static let notifyKey = "messages.weekRecapNotify"
    /// The notification waits for this minute of the day.
    public static let morningMinute = 9 * 60

    /// Days with a value a week needs for its average.
    public static let minimumDays = 4

    /// The review for the week that ended yesterday, when today is the first day of the week.
    /// - Parameter firstWeekday: 1 for Sunday, 2 for Monday (`Calendar.firstWeekday`).
    public static func evaluate(_ days: [Day], today: String, firstWeekday: Int) -> Finding? {
        guard let epoch = Baselines.isoEpochDay(today) else { return nil }
        // 1970-01-01 was a Thursday: weekday 1 is Sunday as in `Calendar`.
        let weekday = ((epoch % 7) + 7 + 4) % 7 + 1
        guard weekday == (firstWeekday == 1 ? 1 : 2) else { return nil }
        let start = HealthspanWindow.dayKey(today, plus: -7), before = HealthspanWindow.dayKey(today, plus: -14)
        let last = days.filter { $0.day >= start && $0.day < today }
        let previous = days.filter { $0.day >= before && $0.day < start }
        func mean(_ rows: [Day], _ value: (Day) -> Double?) -> Double? {
            let values = rows.compactMap(value)
            return values.count >= minimumDays ? values.reduce(0, +) / Double(values.count) : nil
        }
        var numbers: [String: Double] = [:]
        let fields: [(String, (Day) -> Double?, Double)] = [
            ("sleepMin", { $0.sleepMin.flatMap { $0 > 0 ? $0 : nil } }, 1),
            ("charge", { $0.charge }, 1),
            ("steps", { $0.steps.flatMap { $0 > 0 ? $0 : nil } }, 10),
        ]
        for (key, value, step) in fields {
            guard let now = mean(last, value) else { continue }
            let rounded = (now / step).rounded() * step
            numbers[key] = rounded
            if let then = mean(previous, value) { numbers[key + "Delta"] = rounded - (then / step).rounded() * step }
        }
        let figures = ["sleepMin", "charge", "steps"].filter { numbers[$0] != nil }.count
        return figures >= 2 ? Finding(weekStart: start, numbers: numbers) : nil
    }
}
