import Foundation
import StrandTraining

/// What the watch shows about the wearer's lifting over time: per exercise the personal records and a
/// short progress line, and the muscles the last seven days trained. Built on the phone from its whole
/// strength history and carried in the training pack, since the pack's own history holds only the newest
/// workout per exercise.
public struct WatchStrengthProgress: Codable, Equatable, Sendable {
    /// One session's best for an exercise.
    public struct Point: Codable, Equatable, Sendable {
        public var day: String
        /// The best estimated one-rep max of the session's working sets; nil when no set supports one.
        public var bestE1RMKg: Double?
        public var topWeightKg: Double?
        public var volumeKg: Double

        public init(day: String, bestE1RMKg: Double?, topWeightKg: Double?, volumeKg: Double) {
            self.day = day
            self.bestE1RMKg = bestE1RMKg
            self.topWeightKg = topWeightKg
            self.volumeKg = volumeKg
        }
    }

    /// A best and the day it was set.
    public struct Record: Codable, Equatable, Sendable {
        public var value: Double
        public var day: String
        /// For a weight record: the reps it was lifted for.
        public var reps: Int?

        public init(value: Double, day: String, reps: Int? = nil) {
            self.value = value
            self.day = day
            self.reps = reps
        }
    }

    public struct Exercise: Codable, Equatable, Sendable, Identifiable {
        public var exerciseId: String
        public var sessions: Int
        /// The newest sessions, oldest first, at most `maxPoints`.
        public var points: [Point]
        public var heaviest: Record?
        public var bestE1RM: Record?
        public var mostReps: Record?
        public var mostVolume: Record?
        public var id: String { exerciseId }

        public init(exerciseId: String, sessions: Int, points: [Point], heaviest: Record?, bestE1RM: Record?,
                    mostReps: Record?, mostVolume: Record?) {
            self.exerciseId = exerciseId
            self.sessions = sessions
            self.points = points
            self.heaviest = heaviest
            self.bestE1RM = bestE1RM
            self.mostReps = mostReps
            self.mostVolume = mostVolume
        }
    }

    public static let maxPoints = 12
    public static let muscleWindowDays = 7

    public var exercises: [Exercise]
    /// Working sets credited to each muscle over the last seven days, as the phone's muscle map counts
    /// them (full for the primary muscles, half for the others).
    public var muscleWeek: [String: Double]

    public init(exercises: [Exercise], muscleWeek: [String: Double]) {
        self.exercises = exercises
        self.muscleWeek = muscleWeek
    }

    public func exercise(_ id: String) -> Exercise? { exercises.first { $0.exerciseId == id } }

    /// Builds the summary for `exerciseIds` from finished workouts. `oneRepMax` is the app's estimate
    /// (weight, reps) so the watch shows the very figure the phone does.
    public static func build(workouts: [NativeWorkout], definitions: [TrainingExercise], exerciseIds: Set<String>,
                             now: Date, oneRepMax: (Double?, Int?) -> Double?) -> WatchStrengthProgress {
        let oldestFirst = workouts.sorted { $0.startedAt < $1.startedAt }
        var byExercise: [String: [Point]] = [:]
        var records: [String: (heaviest: Record?, e1rm: Record?, reps: Record?, volume: Record?)] = [:]

        for workout in oldestFirst {
            let day = WatchWrite.dayKey(for: Date(timeIntervalSince1970: TimeInterval(workout.startedAt)))
            for logged in workout.exercises where exerciseIds.contains(logged.exerciseId) {
                let sets = logged.sets.filter { $0.isCompleted && $0.phase == .work }
                guard !sets.isEmpty else { continue }
                var best: Double?
                var top: Double?
                var volume = 0.0
                var r = records[logged.exerciseId] ?? (nil, nil, nil, nil)
                for set in sets {
                    if let w = set.weightKg, w > 0 {
                        top = max(top ?? 0, w)
                        if let reps = set.reps { volume += w * Double(reps) }
                        if w > (r.heaviest?.value ?? 0) { r.heaviest = Record(value: w, day: day, reps: set.reps) }
                    }
                    if let e = oneRepMax(set.weightKg, set.reps) {
                        best = max(best ?? 0, e)
                        if e > (r.e1rm?.value ?? 0) { r.e1rm = Record(value: e, day: day) }
                    }
                    if let reps = set.reps, Double(reps) > (r.reps?.value ?? 0) {
                        r.reps = Record(value: Double(reps), day: day)
                    }
                }
                if volume > (r.volume?.value ?? 0) { r.volume = Record(value: volume, day: day) }
                records[logged.exerciseId] = r
                byExercise[logged.exerciseId, default: []].append(
                    Point(day: day, bestE1RMKg: best, topWeightKg: top, volumeKg: volume))
            }
        }

        let exercises = byExercise.keys.sorted().map { id -> Exercise in
            let points = byExercise[id] ?? []
            let r = records[id]
            return Exercise(exerciseId: id, sessions: points.count, points: Array(points.suffix(maxPoints)),
                            heaviest: r?.heaviest, bestE1RM: r?.e1rm, mostReps: r?.reps, mostVolume: r?.volume)
        }

        let floor = Int(now.timeIntervalSince1970) - muscleWindowDays * 86_400
        let defs = Dictionary(definitions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var muscles: [String: Double] = [:]
        for workout in oldestFirst where workout.startedAt >= floor {
            for (muscle, credit) in TrainingMuscleProjection.workout(workout, exercises: defs) {
                muscles[muscle, default: 0] += credit
            }
        }
        return WatchStrengthProgress(exercises: exercises, muscleWeek: muscles.filter { $0.value > 0 })
    }
}
