import Foundation
import StrandAnalytics
import StrandCore
import StrandTraining

extension AICoachEngine {
    /// Keeps the coach's strength plan brief for the planner (K1 to K7). Nothing is built or saved here: the planner
    /// opens with the brief, the core builds the plan from it under the safety layer, and the wearer saves it. The
    /// wearer's own message travels with it so it can be kept with the plan on the device.
    func proposeStrengthPlanTool(input: [String: Any]) -> String {
        let message = messages.last(where: { $0.role == .user })?.text
        guard let brief = PlanCoachBrief.parse(input, message: message), let raw = brief.encoded() else {
            return "Nothing drafted: the brief named nothing the planner can use (goal, days, minutes, place, "
                + "experience, emphasis, focus, body parts, exercises)."
        }
        UserDefaults.standard.set(raw, forKey: PlanCoachBrief.storageKey)
        return "Drafted (NOT a plan yet): the user's wishes are waiting in the strength planner, which builds the plan "
            + "and shows your critiques beside each wish. Do not describe a plan as made or list its exercises."
    }
}
