import Foundation

/// The builder's experience question answered from the log first (Training Load plan §9.3 Paket 2, Q16): it is asked
/// once and preset from the wearer's own strength history, never changed behind their back.
///
/// "Regular" is a week with at least two strength sessions. Twenty-six regular weeks in the last year (about six
/// months) suggests a while, a hundred and four over the log's span (about two years) suggests years. These are NOOP's
/// own round figures for the usual line between linear and periodised progression, named as such.
///
/// Analysis migration required: no. A preset for a question, nothing stored.
public enum ExperienceCheck {
    public struct Suggestion: Equatable, Sendable {
        public let experience: TrainingExperience
        /// Regular weeks counted, for the sentence that says why.
        public let regularWeeks: Int
    }

    public static let whileWeeks = 26
    public static let yearsWeeks = 104

    /// The suggestion from the days with a strength session; nil without a single regular week.
    public static func suggest(sessionDays: [String], today: String) -> Suggestion? {
        // One window for every caller (three years), so the preset cannot differ by how much history a host loaded.
        let earliest = PlannedWeek.addDays(today, -3 * 366)
        var perWeek: [String: Int] = [:]
        for day in sessionDays where day <= today && day >= earliest {
            perWeek[PlannedWeek.weekStart(containing: day, weekStart: .monday), default: 0] += 1
        }
        let regular = perWeek.filter { $0.value >= 2 }
        guard !regular.isEmpty else { return nil }
        let yearAgo = PlannedWeek.addDays(today, -364)
        let lastYear = regular.keys.filter { $0 >= yearAgo }.count
        let all = regular.count
        let level: TrainingExperience = all >= yearsWeeks ? .advanced : (lastYear >= whileWeeks ? .intermediate : .beginner)
        return Suggestion(experience: level, regularWeeks: all)
    }
}
