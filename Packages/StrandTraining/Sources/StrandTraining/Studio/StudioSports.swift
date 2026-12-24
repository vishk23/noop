import Foundation

// MARK: - Training Studio: what each sport asks of the support work (round-2 plan E slices 4c and 5)
//
// A sport goal keeps its played days as fixed sessions; the plan around them adds strength, mobility and sometimes
// conditioning. This table says what that support work leans on for each sport: catalogue exercises the strength
// sessions add (when the wearer's equipment allows them), the mobility drills, and the endurance family that supports
// the sport. Conditioning comes from the season's pre-season phase, the same for every sport (S55).
// The choices are NOOP's reading of common strength-and-conditioning practice, labelled so; none of them is sold as
// injury prevention.
//
// Analysis migration required: no. Planning defaults, not derived values.

/// The support work one sport leans on.
public struct StudioSportProfile: Equatable, Sendable {
    /// Catalogue ids added to the strength sessions, in priority order. Ids the wearer's equipment does not allow are
    /// skipped.
    public let exercises: [String]
    /// Mobility drill keys (`StudioDrill.key`) used instead of the general six.
    public let drills: [String]
    /// The endurance family that supports the sport (walking for golf, hiking for hiking), nil for none.
    public let supportFamily: PlannedDay.Family?

    public init(exercises: [String], drills: [String], supportFamily: PlannedDay.Family? = nil) {
        self.exercises = exercises; self.drills = drills
        self.supportFamily = supportFamily
    }
}

public enum StudioSports {
    /// Drill keys beyond the general mobility six and the Otago moves; each has a name on every platform.
    public static let sportDrillKeys = ["wall-slide", "hip-circles", "wrist-circles", "side-lunge-stretch"]

    /// The profile of a sport, nil for `other` (the general plan).
    public static func profile(_ sport: StudioGoal.Sport) -> StudioSportProfile? {
        switch sport {
        case .climbing:
            // Vertical pull and grip, push as the antagonist, trunk; shoulders and hips get mobility. No finger-board
            // loading: the wall trains the fingers (NOOP).
            return StudioSportProfile(exercises: ["exdb:0651", "exdb:2133", "exdb:1326", "exdb:1016", "exdb:0276"],
                                      drills: ["wall-slide", "thoracic-rotation", "hip-90-90", "wrist-circles",
                                               "hip-circles", "cat-cow"])
        case .martialArts:
            // Full-body power, grip and rounds: 3 to 5 rounds of 3 minutes hard with 1 minute easy (NOOP).
            return StudioSportProfile(exercises: ["exdb:2133", "exdb:1302", "exdb:1353", "exdb:0276"],
                                      drills: ["hip-90-90", "thoracic-rotation", "hip-circles", "wrist-circles",
                                               "worlds-greatest-stretch", "ankle-rocks"])
        case .golf:
            // Rotation and anti-rotation, single-leg stance; walking supports the round.
            return StudioSportProfile(exercises: ["exdb:0979", "exdb:0243", "exdb:0431", "exdb:0276"],
                                      drills: ["thoracic-rotation", "hip-90-90", "hip-circles", "wall-slide",
                                               "cat-cow", "ankle-rocks"], supportFamily: .walking)
        case .hiking:
            // Step-ups, side lunges, calves and carrying; the long weekend hike grows like a long run.
            return StudioSportProfile(exercises: ["exdb:0431", "exdb:1410", "exdb:2133"],
                                      drills: ["ankle-rocks", "couch-stretch", "hip-circles", "side-lunge-stretch",
                                               "hip-90-90", "cat-cow"], supportFamily: .hiking)
        case .skiing:
            // Eccentric and lateral legs, trunk.
            return StudioSportProfile(exercises: ["exdb:1410", "exdb:0431", "exdb:0276"],
                                      drills: ["side-lunge-stretch", "hip-circles", "ankle-rocks", "couch-stretch",
                                               "hip-90-90", "thoracic-rotation"])
        case .tennis, .padel:
            // Lateral work, rotation, the back of the shoulder; short intervals.
            return StudioSportProfile(exercises: ["exdb:1410", "exdb:0979", "exdb:0993", "exdb:0276"],
                                      drills: ["wall-slide", "thoracic-rotation", "side-lunge-stretch", "hip-circles",
                                               "wrist-circles", "ankle-rocks"])
        case .athleticsSprintJump:
            // Power: the jump squat. The plyometric block of the plan (40 to 100 ground contacts) waits for a check
            // against the NSCA guidance (S56).
            return StudioSportProfile(exercises: ["exdb:0053", "exdb:0431", "exdb:0276"],
                                      drills: ["hip-90-90", "couch-stretch", "ankle-rocks", "hip-circles",
                                               "worlds-greatest-stretch", "side-lunge-stretch"])
        case .athleticsThrows:
            // Medicine-ball throws and rotation.
            return StudioSportProfile(exercises: ["exdb:1302", "exdb:1353", "exdb:0979", "exdb:0243"],
                                      drills: ["thoracic-rotation", "wall-slide", "hip-90-90", "hip-circles",
                                               "wrist-circles", "cat-cow"])
        case .football, .basketball, .rugby, .handball, .volleyball, .hockey:
            // Team sports: single-leg strength, lateral legs, trunk; intervals in pre-season.
            return StudioSportProfile(exercises: ["exdb:0431", "exdb:1410", "exdb:0276"],
                                      drills: ["hip-90-90", "couch-stretch", "ankle-rocks", "side-lunge-stretch",
                                               "hip-circles", "worlds-greatest-stretch"])
        case .other:
            return nil
        }
    }

    /// The sport profile the plan leans on: the highest-ranked sport goal with one.
    public static func leading(_ goals: StudioGoalStack) -> (goal: StudioGoal, profile: StudioSportProfile)? {
        for g in goals.goals where g.kind == .sport {
            if let s = g.sport, let p = profile(s) { return (g, p) }
        }
        return nil
    }

    /// Whether an exercise loads the legs: a leg movement, or a leg or hip muscle as its main mover (most of the
    /// sport list carries no reviewed movement yet).
    static func loadsLegs(_ exercise: TrainingExercise) -> Bool {
        if let p = TrainingMuscleProjection.anatomy(for: exercise)?.movementPattern,
           SolverStrength.legPatterns.contains(p) || p == .carry { return true }
        return ["quadriceps", "glutes", "hamstrings", "calves", "adductors", "abductors"]
            .contains(exercise.primaryMuscleId ?? "")
    }

    /// Whether an exercise can be done with what the wearer has: an empty set at the gym is a full gym.
    static func usable(_ exercise: TrainingExercise, equipment: Set<String>) -> Bool {
        guard !equipment.isEmpty else { return true }
        return exercise.equipmentIds.allSatisfy { equipment.contains($0) || $0 == "bodyweight" }
    }
}
