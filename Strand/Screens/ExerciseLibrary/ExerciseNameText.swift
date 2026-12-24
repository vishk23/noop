import Foundation
import StrandTraining

/// An exercise's name in the app's language, for the screens: a door onto the core's one resolver
/// (`ExerciseTitles`), so the iPhone, the Mac, the watch and Android name an exercise the same way. Every catalogue
/// exercise has a translated title per language; the wearer's own exercises and any id without a translation keep
/// their stored title. The stored title never changes.
enum ExerciseNameText {
    static func title(id: String, fallback: String) -> String {
        ExerciseTitles.title(id: id, english: fallback)
    }

    static func title(_ exercise: TrainingExercise) -> String { ExerciseTitles.title(exercise) }

    /// Whether a library search matches the exercise, by its English name or the shown one.
    static func matches(_ exercise: TrainingExercise, query: String) -> Bool { ExerciseTitles.matches(exercise, query: query) }
}
