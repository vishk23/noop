import Foundation

/// When two catalogue entries are one exercise. NOOP's own starter list and the bundled ExerciseDB list both carry
/// the common lifts (bench press is `noop:barbell-bench-press` and `exdb:0025`), and ExerciseDB itself repeats a
/// few titles under two ids. A plan that treats them as two exercises puts bench press twice into one session.
///
/// The key is the reviewed anatomy id when the exercise resolves onto one: provider ids and names already resolve
/// there, so this is the same identity imported history uses. An exercise without a reviewed identity is keyed by
/// its title folded to letters and digits, which catches the repeated ExerciseDB titles. Stored workouts keep the id
/// they were logged under; readers group through this key instead of rewriting anything.
public enum ExerciseIdentity {

    /// The key shared by every catalogue entry that is the same exercise.
    public static func key(_ exercise: TrainingExercise) -> String {
        key(exercise, anatomy: TrainingMuscleProjection.anatomy(for: exercise))
    }

    /// The key, when the caller already resolved the anatomy.
    public static func key(_ exercise: TrainingExercise, anatomy: ExerciseAnatomy?) -> String {
        if let anatomy, !anatomy.id.hasPrefix(fallbackPrefix) { return "anatomy:" + anatomy.id }
        return "title:" + folded(exercise.title)
    }

    /// The catalogue exercise a key stands for: an exercise id as it is, else the first entry whose key it is (the
    /// athlete model stores lifts by key, the catalogue and the goals by id). Nil when no entry carries it.
    public static func exercise(forKey key: String, in catalog: [TrainingExercise]) -> TrainingExercise? {
        catalog.first { $0.id == key } ?? catalog.first { self.key($0) == key }
    }

    /// The key under which logged history and records are joined, or nil to keep the exercise's own id. Only a
    /// reviewed identity joins: its entries share one muscle definition, while two ExerciseDB entries that merely
    /// share a title may not. Every history reader uses this one rule, so "last time" and the record agree.
    public static func historyKey(_ exercise: TrainingExercise) -> String? {
        let k = key(exercise)
        return k.hasPrefix("anatomy:") ? k : nil
    }

    /// Which of two entries for the same exercise is shown and planned: NOOP's own first (its name and picture are
    /// the ones the app wrote), then the wearer's, then an import, then ExerciseDB; the id settles the rest.
    public static func preferred(_ a: TrainingExercise, over b: TrainingExercise) -> Bool {
        let (ra, rb) = (rank(a.source), rank(b.source))
        return ra != rb ? ra < rb : a.id < b.id
    }

    /// One entry per exercise, the preferred one, in the order the list first named each exercise.
    public static func distinct(_ exercises: [TrainingExercise]) -> [TrainingExercise] {
        var best: [String: TrainingExercise] = [:]
        var order: [String] = []
        for exercise in exercises {
            let k = key(exercise)
            if let current = best[k] {
                if preferred(exercise, over: current) { best[k] = exercise }
            } else {
                best[k] = exercise
                order.append(k)
            }
        }
        return order.compactMap { best[$0] }
    }

    /// The ids in `library` that are the same exercise as `exerciseId`, itself included.
    public static func siblings(of exerciseId: String, in library: [TrainingExercise]) -> Set<String> {
        guard let exercise = library.first(where: { $0.id == exerciseId }) else { return [exerciseId] }
        let k = key(exercise)
        return Set(library.filter { key($0) == k }.map(\.id)).union([exerciseId])
    }

    /// The prefix `TrainingMuscleProjection` gives an exercise it could not resolve onto reviewed anatomy.
    static let fallbackPrefix = "exercise:"

    public static func folded(_ title: String) -> String {
        String(title.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    private static func rank(_ source: TrainingContentSource) -> Int {
        switch source {
        case .noop: return 0
        case .user: return 1
        case .imported: return 2
        case .exerciseDB: return 3
        }
    }
}
