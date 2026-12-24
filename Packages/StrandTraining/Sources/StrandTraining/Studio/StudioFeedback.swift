import Foundation

// MARK: - Training Studio: what the wearer says about the plan
//
// One answer of the wearer: how a session felt, whether a week was too much, whether an exercise is liked, whether a
// session was too long. Effort after a session is not here: it stays in the one session-RPE store
// (`TrainingSessionRating`), so the training load reads one source. Ids are built from what the answer is about, so
// answering again replaces the earlier answer instead of adding a second one (round-2 plan B.1).
//
// Analysis migration required: no. Answers are the wearer's input.

public struct StudioFeedback: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case feeling, week, exercise, length }

    public let id: String
    public var planId: String
    /// The day the answer is about (yyyy-MM-dd).
    public var day: String
    public var kind: Kind
    public var sessionId: String?
    public var family: PlannedDay.Family?
    public var exerciseId: String?
    /// feeling −2…2; week −1 too little, 0 about right, +1 too much; exercise −1 or +1; length −1 too short, +1 too long.
    public var value: Int
    public var createdAt: Int

    public init(id: String, planId: String, day: String, kind: Kind, sessionId: String? = nil,
                family: PlannedDay.Family? = nil, exerciseId: String? = nil, value: Int, createdAt: Int) {
        self.id = id; self.planId = planId; self.day = day; self.kind = kind; self.sessionId = sessionId
        self.family = family; self.exerciseId = exerciseId; self.value = value; self.createdAt = createdAt
    }

    /// The values a kind accepts; an answer outside them is never stored.
    public static func accepts(_ kind: Kind, value: Int) -> Bool {
        switch kind {
        case .feeling: return (-2...2).contains(value)
        case .week: return (-1...1).contains(value)
        case .exercise, .length: return value == -1 || value == 1
        }
    }

    public var isValid: Bool { Self.accepts(kind, value: value) && !planId.isEmpty && StudioDay.weekday(day) != nil }

    /// How a session felt, on the Feeling Scale folded to five points (Hardy & Rejeski 1989): −2 rough … +2 great.
    public static func feeling(planId: String, day: String, session: StudioSession, value: Int,
                               createdAt: Int) -> StudioFeedback {
        StudioFeedback(id: "feeling:\(planId):\(day):\(session.id)", planId: planId, day: day, kind: .feeling,
                       sessionId: session.id, family: session.family, value: value, createdAt: createdAt)
    }
}
