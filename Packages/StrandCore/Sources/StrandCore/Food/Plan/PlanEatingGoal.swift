import Foundation
import StrandTraining

/// The strength planner's eating card (2026-12-07): a goal picked there becomes an eating plan that knows the wearer
/// trains for strength. A new plan starts from the planner's own defaults; an existing plan only takes the goal,
/// through `DietPlanChange` like any other change, so every safety line of the food page holds. Nothing here sets
/// calories itself: `DietTargets` does that from the plan.
///
/// Analysis migration required: no. A setting the wearer chose, nothing derived.
public enum PlanEatingGoal {

    /// The eating plan after the card, or nil when there is nothing to write (no weight to start from). `strength` is
    /// false for a plan without strength sessions (an endurance-only Studio plan), so the protein target does not count
    /// strength days the plan does not have.
    public static func apply(_ goal: PlanIntake.EatingGoal, to existing: DietPlan?, today: String,
                             weightKg: Double?, now: Int, strength: Bool = true) -> DietPlan? {
        let dietGoal = DietPlan.Goal(rawValue: goal.rawValue) ?? .maintain
        if var plan = existing {
            plan = DietPlanChange(goal: dietGoal, rationale: "", createdAt: now)
                .apply(to: plan, today: today, weightKg: weightKg ?? plan.startWeightKg)
            plan.strength = strength
            return plan
        }
        guard let weightKg, weightKg > 0 else { return nil }
        return DietPlan(goal: dietGoal, strength: strength, startDay: today, startWeightKg: weightKg)
    }
}
