import Foundation

/// The test week of a new plan (W1 of the 2026-12-08 decisions): the plan starts at once, and after its first
/// sessions a card asks "Did the weights fit?" with a weight for each exercise that was clearly off. It offers and
/// never changes anything by itself; the quiet session-to-session step stays `TrainingProgressionEngine`'s.
///
/// An exercise is clearly off when the weight its first session suggests for the top of its rep range, two reps
/// short of failure, is at least two weight steps and 7.5 % away from what was lifted. The estimate is Epley's
/// (`w × (1 + reps / 30)`) on the best working set, counting the reps the wearer said were left in reserve; without
/// an effort rating one rep in reserve is assumed.
///
/// Analysis migration required: no. An offer read from logged sets; a taken suggestion is a plan edit.
public enum TestWeekCheck {

    public struct Suggestion: Equatable, Sendable {
        public let routineId: UUID
        public let entryId: UUID
        public let exerciseId: String
        public let loggedKg: Double
        public let suggestedKg: Double
        public var isHeavier: Bool { suggestedKg > loggedKg }
    }

    /// How long after a plan is made its first sessions count as the test week.
    public static let windowDays = 10
    public static let minimumSteps = 2.0
    public static let minimumShare = 0.075
    static let assumedReserve = 1
    static let targetReserve = 2
    /// Sets past this many reps say too little about a heavy set, and the estimate is capped at `estimateCeiling`.
    static let repCeiling = 15
    static let estimateCeiling = 20

    /// The suggestions for `program`, empty once the card was answered or the test week is over.
    public static func suggestions(program: TrainingProgram, routines: [TrainingRoutine], workouts: [NativeWorkout],
                                   today: String, weightStepKg: Double) -> [Suggestion] {
        guard program.targets.testWeekAnswered != true, program.kind == .strength else { return [] }
        let made = TrainingBlockState.dayKey(Date(timeIntervalSince1970: TimeInterval(program.createdAt)))
        guard let age = TrainingBlockState.dayDifference(from: made, to: today), (0...windowDays).contains(age)
        else { return [] }
        let own = routines.filter { $0.programId == program.id }
        let routineIds = Set(own.map(\.id))
        let first = workouts.filter { $0.plannedDay >= made && $0.plannedDay <= today }
            .sorted { $0.startedAt < $1.startedAt }
        let step = max(0.5, weightStepKg)
        var out: [Suggestion] = []
        for routine in TrainingProgramEditing.inWeekOrder(own, schedule: program.schedule) {
            for entry in routine.exercises {
                guard let top = entry.sets.first(where: { $0.phase == .work })?.repsMax
                        ?? entry.sets.first(where: { $0.phase == .work })?.repsMin,
                      let logged = first.lazy.flatMap(\.exercises).first(where: {
                          $0.exerciseId == entry.exerciseId && ($0.routineId.map(routineIds.contains) ?? false)
                      }),
                      let best = best(logged.sets) else { continue }
                let e1rm = best.weight * (1 + Double(min(estimateCeiling, best.reps + best.reserve)) / 30)
                let raw = e1rm / (1 + Double(top + targetReserve) / 30)
                let suggested = (raw / step).rounded(.down) * step
                let gap = abs(suggested - best.weight)
                guard suggested > 0, gap >= minimumSteps * step, gap >= minimumShare * best.weight else { continue }
                out.append(Suggestion(routineId: routine.id, entryId: entry.id, exerciseId: entry.exerciseId,
                                      loggedKg: best.weight, suggestedKg: suggested))
            }
        }
        return out
    }

    /// The best completed working set by estimate, with the reps left in reserve.
    static func best(_ sets: [NativeWorkoutSet]) -> (weight: Double, reps: Int, reserve: Int)? {
        sets.filter { $0.phase == .work && $0.isCompleted }
            .compactMap { set -> (weight: Double, reps: Int, reserve: Int)? in
                guard let weight = set.weightKg, weight > 0, let reps = set.reps, reps > 0, reps <= repCeiling
                else { return nil }
                let reserve = set.effort.map { Int(($0.scale == .rir ? $0.value : 10 - $0.value).rounded()) }
                return (weight, reps, max(0, min(5, reserve ?? assumedReserve)))
            }
            .max { $0.weight * Double(30 + $0.reps + $0.reserve) < $1.weight * Double(30 + $1.reps + $1.reserve) }
    }

    /// The plan's routines with the taken suggestions written into their working sets.
    public static func taking(_ taken: [Suggestion], in routines: [TrainingRoutine], now: Int) -> [TrainingRoutine] {
        routines.map { routine in
            let mine = taken.filter { $0.routineId == routine.id }
            guard !mine.isEmpty else { return routine }
            var changed = routine
            for suggestion in mine {
                guard let index = changed.exercises.firstIndex(where: { $0.id == suggestion.entryId }) else { continue }
                for set in changed.exercises[index].sets.indices where changed.exercises[index].sets[set].phase == .work {
                    changed.exercises[index].sets[set].targetWeightKg = suggestion.suggestedKg
                }
            }
            changed.updatedAt = now
            return changed
        }
    }
}
