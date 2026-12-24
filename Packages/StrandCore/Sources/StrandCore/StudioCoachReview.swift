import Foundation
import StrandTraining

// i18n: prompt: the instruction and context block go to the coach's model, never onto a screen.

// StudioCoachReview.swift — the coach's weekly look at a followed Studio plan (round-2 plan C.P6, S52). It rides on
// the coach's existing weekly review (once in seven days, only with proactive messages at their normal level, only
// with a provider and data consent): with a plan being followed and the switch on (recommended, on by default), the
// review reads the plan and the week and may propose ONE change, always as a draft the wearer starts or leaves.
// Both platforms read the switch, the gate and the instruction from here.
//
// Analysis migration required: no.

public enum StudioCoachReview {
    /// The device setting; missing means on.
    public static let settingKey = "coach.studioWeeklyReview"

    public static func isOn(_ stored: Bool?) -> Bool { stored ?? true }

    /// Whether this week's review is about the Studio plan.
    public static func applies(switchOn: Bool, hasActivePlan: Bool) -> Bool { switchOn && hasActivePlan }

    /// The plan the review talks about, in outline, for the coach's context.
    public static func contextBlock(_ plan: StudioPlan, today: String, titles: [String: String]) -> String {
        "TRAINING STUDIO PLAN BEING FOLLOWED (outline; get_plan_context has the details):\n"
            + StudioCoachBridge.renderPlanOutline(plan, today: today, titles: titles)
    }

    /// The instruction of the weekly review when it is about the Studio plan. Without tools the review can only talk.
    public static func instruction(toolsActive: Bool) -> String {
        guard toolsActive else {
            return """
            It's the weekly review of my Training Studio plan. From the plan outline and the data above, in a short \
            paragraph or two: what went well, where it slipped (missed sessions are information, never laziness), \
            and ONE thing that could change next week. It stays a suggestion; nothing changes unless I change it.
            """
        }
        return """
        It's the weekly review of my Training Studio plan. Call get_plan_context to see the plan, this week's done \
        sessions and what I answered, and get_range_report for the week's data. Then, in a short paragraph or two: \
        what went well, where it slipped (missed sessions and answers are information, never laziness), and at most \
        ONE change for next week. If a change would help, propose it with revise_training_plan as a draft and say it \
        waits for me in Training Studio; never say it was applied. If the plan fits, say so and propose nothing. \
        No cycle phases, no promises about weight or injuries, a coach's weekly word, not a report.
        """
    }
}
