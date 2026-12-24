import Foundation
import StrandAnalytics
import StrandTraining

/// The one mapping from the safety layer (Q67, `TrainingSafety`) to what the strength planner holds back
/// (`PlanLimits`). Both platforms build a plan through it, so a pregnancy or an open warning sign shapes the plan the
/// same way on the iPhone and on Android.
public enum PlanSafety {

    public static func limits(_ c: TrainingSafety.Constraints) -> PlanLimits {
        PlanLimits(stop: c.stop, holdWeights: c.noProgression && !c.stop, noMaxStrength: c.noMaxStrengthGoals,
                   clearance: c.clearanceNote)
    }

    /// The limits from the stored safety record and the profile's age, as the planner reads them.
    public static func limits(settingsJSON: String?, age: Int?) -> PlanLimits {
        limits(TrainingSafety.constraints(TrainingSafety.Settings.decode(settingsJSON),
                                          TrainingSafety.Inputs(age: age)))
    }

    /// Whether a programme from the catalogue may be offered: maximal-strength systems are held back while the
    /// safety layer says so (under 18, pregnancy, postpartum).
    public static func offers(_ template: TrainingProgramCatalog.Template, limits: PlanLimits) -> Bool {
        !(limits.noMaxStrength && template.isMaxStrength)
    }
}
