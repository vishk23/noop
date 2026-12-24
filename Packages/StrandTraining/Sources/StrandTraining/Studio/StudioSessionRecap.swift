import Foundation

// MARK: - Training Studio: the screen after a session
//
// What the completion screen says about a finished session, from the plan and the player alone: how long, how many
// steps, how much of it in the pulse range, how far this week's sessions for each goal the session served have come,
// and what comes next. Pure, so iPhone, watch and Android say the same (round-2 plan B.4.1).
//
// Analysis migration required: no.

public struct StudioSessionRecap: Equatable, Sendable {
    /// This week's sessions for one goal the finished session served.
    public struct GoalLine: Equatable, Sendable {
        public var goal: StudioGoal
        public var done: Int
        public var planned: Int
    }

    public struct Next: Equatable, Sendable {
        public var day: String
        public var session: StudioSession
    }

    public var minutes: Int
    /// Steps done and the session's steps; nil without a guided script.
    public var stepsDone: Int?
    public var stepsTotal: Int?
    /// Whole percent of the pulse-range seconds inside the range; nil when no pulse was read in such a step.
    public var inBandPercent: Int?
    /// At most two, in the goal stack's order.
    public var goals: [GoalLine]
    public var next: Next?
    /// The first session the wearer finished in this plan.
    public var isFirst: Bool

    /// Goal lines shown at most.
    public static let maxGoalLines = 2

    /// - Parameters:
    ///   - week: the plan week the session belongs to, when it was opened from another week than `day`'s.
    ///   - doneThisWeek: ids of that week's sessions already done before this one.
    ///   - doneBefore: sessions of this plan done before this one, any week.
    public static func make(plan: StudioPlan, session: StudioSession, day: String, week sessionWeek: Int? = nil,
                            seconds: Int, player: GuidedPlayer?, doneThisWeek: Set<String>,
                            doneBefore: Int) -> StudioSessionRecap {
        let done = doneThisWeek.union([session.id])
        let week = (sessionWeek ?? plan.weekIndex(of: day)).map { plan.week($0) } ?? []
        let goals = plan.goals.goals.filter { session.serves.contains($0.id) }.prefix(maxGoalLines).map { goal in
            let serving = week.filter { $0.serves.contains(goal.id) && $0.intent != .rest }
            return GoalLine(goal: goal, done: serving.filter { done.contains($0.id) }.count, planned: serving.count)
        }.filter { $0.planned > 0 }
        let stepsTotal = player.map(\.stepCount).flatMap { $0 > 0 ? $0 : nil }
        let stepsDone = player.flatMap { p in stepsTotal.map { max(0, min($0, p.current) - p.skippedSteps) } }
        return StudioSessionRecap(
            minutes: Int((Double(max(0, seconds)) / 60).rounded()),
            stepsDone: stepsDone, stepsTotal: stepsTotal,
            inBandPercent: player?.inBandShare.map { Int(($0 * 100).rounded()) },
            goals: Array(goals),
            next: plan.nextSession(after: day, sessionId: session.id).map { Next(day: $0.day, session: $0.session) },
            isFirst: doneBefore == 0)
    }
}
