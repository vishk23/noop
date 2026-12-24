import Foundation

/// Swap suggestions and "this joint hurts" (Training Load plan §9.3 Paket 2, Q24, Q25, Q73).
///
/// A swap is suggested by movement pattern first, then by how many of the exercise's main muscles the other one
/// also trains, then by whether the wearer has its equipment, from the reviewed anatomy (`TrainingMuscleProjection`).
/// An exercise the wearer said hurts a joint is left out of the suggestions until two weeks have passed. When the
/// same exercise is reported again within two weeks, the app says once that it is worth having it looked at; it
/// never names a cause or a diagnosis.
///
/// Analysis migration required: no. Settings and suggestions only, no derived value is stored.
public enum ExerciseSwap {

    /// One "this joint hurts" report: the exercise and the day.
    public struct PainReport: Codable, Equatable, Sendable {
        public let exerciseId: String
        public let day: String
        public init(exerciseId: String, day: String) { self.exerciseId = exerciseId; self.day = day }
    }

    /// The settings key the reports live under (both platforms, in the backup list).
    public static let settingsKey = "training.jointPainReports"
    /// How long a report keeps an exercise out of the suggestions, and the window for "again".
    public static let holdDays = 14

    public static func decode(_ json: String?) -> [PainReport] {
        guard let json, let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode([PainReport].self, from: data) else { return [] }
        return list
    }

    public static func encode(_ reports: [PainReport]) -> String {
        (try? JSONEncoder().encode(reports)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    /// Adds a report and keeps only the last 60 days of them.
    public static func report(_ exerciseId: String, on day: String, to reports: [PainReport]) -> [PainReport] {
        let kept = reports.filter { (TrainingBlockState.dayDifference(from: $0.day, to: day) ?? 0) <= 60 }
        return kept + [PainReport(exerciseId: exerciseId, day: day)]
    }

    /// The exercises reported within the last `holdDays`.
    public static func held(_ reports: [PainReport], today: String) -> Set<String> {
        Set(reports.filter { (TrainingBlockState.dayDifference(from: $0.day, to: today) ?? .max) < holdDays }
            .map(\.exerciseId))
    }

    /// Whether `exerciseId` was reported at least twice within two weeks up to today, the moment to suggest
    /// having it looked at.
    public static func recurring(_ exerciseId: String, in reports: [PainReport], today: String) -> Bool {
        reports.filter { $0.exerciseId == exerciseId
            && (TrainingBlockState.dayDifference(from: $0.day, to: today) ?? .max) < holdDays }.count >= 2
    }

    /// Up to `limit` exercises to swap `exercise` for, best first. `equipment` is what the wearer has (empty means
    /// no filter, as the library's own setting); `held` are exercises a joint report keeps out.
    public static func suggestions(for exercise: TrainingExercise, library: [TrainingExercise],
                                   equipment: Set<String> = [], held: Set<String> = [],
                                   limit: Int = 5) -> [TrainingExercise] {
        guard let anatomy = TrainingMuscleProjection.anatomy(for: exercise) else { return [] }
        let main = Set(anatomy.primaryMuscleIds)
        let scored: [(TrainingExercise, Int)] = library.compactMap { other in
            guard other.id != exercise.id, !held.contains(other.id),
                  let a = TrainingMuscleProjection.anatomy(for: other) else { return nil }
            let samePattern = a.movementPattern == anatomy.movementPattern && anatomy.movementPattern != .other
            let shared = main.intersection(a.primaryMuscleIds).count
            guard samePattern || shared > 0 else { return nil }
            let hasGear = equipment.isEmpty || other.equipmentIds.allSatisfy { equipment.contains($0.lowercased()) }
            guard hasGear else { return nil }
            return (other, (samePattern ? 100 : 0) + shared * 10 + (other.mode == exercise.mode ? 1 : 0))
        }
        // Two catalogues can hold the same exercise under two ids (`ExerciseIdentity`): an exercise already
        // offered, or the exercise itself, is offered once at most, as its preferred entry, since two rows saying
        // the same thing are no choice.
        var seen: Set<String> = [ExerciseIdentity.key(exercise)]
        return scored.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.title != $1.0.title { return $0.0.title < $1.0.title }
            return ExerciseIdentity.preferred($0.0, over: $1.0)
        }
            .filter { seen.insert(ExerciseIdentity.key($0.0)).inserted }
            .prefix(limit).map(\.0)
    }
}
