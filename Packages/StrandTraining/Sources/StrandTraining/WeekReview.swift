import Foundation

/// Last week of a plan in two sentences (Training Load plan §9.3 Paket 2, Q46), with the plan's urgency setting the
/// tone (Q61): the first sentence says what happened against the plan, the second what comes next. A long-term
/// goal stays calm and never presses; a goal with a date counts the weeks left; a date that matters says so when
/// sessions were missed and offers to fit the plan to the week instead (never a reminder or a streak, Q17).
/// Urgency only changes the words, never a safety limit.
///
/// Analysis migration required: no. Worked out from the log when shown.
public enum WeekReview {
    public enum First: Equatable, Sendable { case all(done: Int), some(done: Int, planned: Int), none, unplanned(done: Int) }
    public enum Second: Equatable, Sendable {
        case keepGoing, weeksLeft(Int), missedImportant(weeksLeft: Int), fitToWeek, dateReached
    }

    public struct Review: Equatable, Sendable { public let first: First; public let second: Second }

    /// `done` sessions in last week against `planned`; `today` and the intent's date give the weeks left.
    public static func make(done: Int, planned: Int?, intent: PlanIntent?, today: String) -> Review {
        make(done: done, planned: planned, dueDay: intent?.dueDay, urgency: intent?.urgency ?? .longTerm, today: today)
    }

    /// The same review from a date and its urgency, for plans that carry them without a `PlanIntent` (the Studio).
    public static func make(done: Int, planned: Int?, dueDay: String?, urgency: PlanIntent.Urgency,
                            today: String) -> Review {
        let first: First
        if let planned, planned > 0 {
            first = done >= planned ? .all(done: done) : (done == 0 ? .none : .some(done: done, planned: planned))
        } else {
            first = .unplanned(done: done)
        }
        let missed: Bool = { if case .some = first { return true }; if case .none = first { return true }; return false }()
        let daysLeft = dueDay.flatMap { TrainingBlockState.dayDifference(from: today, to: $0) }
        // A date more than a week gone says nothing more about it; the review falls back to the calm sentence.
        let weeksLeft = daysLeft.flatMap { $0 < -7 ? nil : max(0, Int((Double($0) / 7).rounded(.up))) }
        let second: Second
        switch (urgency, weeksLeft) {
        case (_, 0?): second = .dateReached
        case (.datedImportant, let w?): second = missed ? .missedImportant(weeksLeft: w) : .weeksLeft(w)
        case (.dated, let w?): second = .weeksLeft(w)
        default: second = missed && first == .none ? .fitToWeek : .keepGoing
        }
        return Review(first: first, second: second)
    }
}
