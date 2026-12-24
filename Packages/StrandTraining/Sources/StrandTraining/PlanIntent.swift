import Foundation

/// Why a plan exists and how it fits the wearer's day (Training Load plan §9.3 Paket 2, Q46, Q61): the goal, how
/// urgent it is (long-term, or by a date and whether that date matters), and an if-then plan, "after work, I train
/// at home". The if-then plan follows implementation intentions (Gollwitzer 1999): naming when and where makes a
/// planned session more likely to happen than the intention alone. Picked from fixed options, never typed.
///
/// Stored inside the plan's targets (a JSON column), so a plan saved before it existed reads as having none.
/// Urgency sets tone and follow-up only; it never moves a safety limit (Q61).
public struct PlanIntent: Codable, Equatable, Sendable {
    public enum Goal: String, Codable, CaseIterable, Sendable { case stronger, muscle, healthy, sport, everyday }
    public enum Cue: String, Codable, CaseIterable, Sendable { case beforeWork, lunchBreak, afterWork, evening, weekendMorning }
    public enum Place: String, Codable, CaseIterable, Sendable { case home, gym, outside }
    public enum Urgency: String, Codable, Sendable { case longTerm, dated, datedImportant }

    public var goal: Goal
    /// The day the goal is for (yyyy-MM-dd), nil for a long-term goal.
    public var dueDay: String?
    /// Whether the date matters to the wearer (an event, a test), only with a date.
    public var important: Bool
    public var cue: Cue?
    public var place: Place?

    public init(goal: Goal, dueDay: String? = nil, important: Bool = false, cue: Cue? = nil, place: Place? = nil) {
        self.goal = goal
        self.dueDay = dueDay.flatMap { $0.count == 10 ? $0 : nil }
        self.important = self.dueDay != nil && important
        self.cue = cue
        self.place = place
    }

    public var urgency: Urgency { dueDay == nil ? .longTerm : (important ? .datedImportant : .dated) }

    /// The emphasis a goal suggests for the builder; the wearer can still change it.
    public static func emphasis(for goal: Goal) -> TrainingEmphasis {
        switch goal {
        case .stronger: return .strength
        case .muscle: return .hypertrophy
        case .healthy, .sport, .everyday: return .balanced
        }
    }
}
