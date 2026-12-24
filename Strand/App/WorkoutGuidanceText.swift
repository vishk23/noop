import Foundation
import StrandAnalytics

/// The iPhone's door to `GuidedWorkoutText` (shared with the Android core): it adds the wearer's distance unit.
enum WorkoutGuidanceText {
    static func title(_ kind: WorkoutGuidance.Phase.Kind) -> String { GuidedWorkoutText.title(kind) }

    static func announcement(_ phase: WorkoutGuidance.Phase, system: UnitSystem = .metric) -> String {
        GuidedWorkoutText.announcement(phase, imperial: system == .imperial)
    }

    static func paceRange(_ p: WorkoutGuidance.PaceTarget, system: UnitSystem) -> String {
        GuidedWorkoutText.paceRange(p, imperial: system == .imperial)
    }

    static func cue(_ c: WorkoutPaceCoach.Cue) -> String { GuidedWorkoutText.cue(c) }
}
