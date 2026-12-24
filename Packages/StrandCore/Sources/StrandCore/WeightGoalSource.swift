import Foundation
import StrandAnalytics

// WeightGoalSource.swift — the one target weight (round-2 plan C.P3.1, S49). The weight page, the Studio's weight card
// and the coach read the same resolver: the active weight goal first, the diet plan's own goal weight only while no
// weight goal exists. A Studio plan keeps no target weight of its own (`StudioGoal.targetWeightKg` stays decodable for
// old plans and is no longer read).
//
// Analysis migration required: no.

public enum WeightGoalSource {
    /// The active weight goal's values, plain so the core needs no goal store.
    public struct GoalValues: Equatable, Sendable {
        public var target: Double?
        public var baseline: Double?
        public var createdAt: Date
        public var targetDate: Date?
        public var band: Double?
        public var milestones: [Double]
        public init(target: Double?, baseline: Double?, createdAt: Date, targetDate: Date? = nil, band: Double? = nil,
                    milestones: [Double] = []) {
            self.target = target; self.baseline = baseline; self.createdAt = createdAt; self.targetDate = targetDate
            self.band = band; self.milestones = milestones
        }
    }

    /// The goal the weight page and the Studio show, or nil without a target anywhere.
    public static func resolve(goal: GoalValues?, plan: DietPlan?) -> WeightTracker.Goal? {
        if let goal, let target = goal.target {
            return WeightTracker.Goal(baseline: goal.baseline ?? target, target: target, createdAt: goal.createdAt,
                                      targetDate: goal.targetDate, band: goal.band, storedMilestones: goal.milestones)
        }
        guard let plan, plan.goal == .lose || plan.goal == .gain, let target = plan.goalWeightKg,
              let start = WeightSeries.date(forDay: plan.startDay) else { return nil }
        return WeightTracker.Goal(baseline: plan.startWeightKg, target: target, createdAt: start)
    }
}
