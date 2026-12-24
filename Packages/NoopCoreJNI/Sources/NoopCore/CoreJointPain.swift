import Foundation
import StrandTraining
import WhoopStore

/// `training.jointPain`: "this joint hurts" for Android, the iPhone's `reportJointPain` in the core (Q24, Q73). It
/// records the report, keeps the reported exercise out of the swaps for two weeks and says when the same exercise
/// hurt twice in two weeks. Android stores the returned `reports` in its own preferences; the core keeps the same list
/// under `ExerciseSwap.settingsKey`, where the shared coach reads it (`CoreDefaults` keeps it across launches).
enum CoreJointPain {
    struct Output: Encodable {
        var reports: String
        var title: String
        var suggestions: [[String]]
        var library: String, keep: String
    }

    /// Keeps `reports` where the shared coach reads them.
    static func adopt(_ reports: String) {
        UserDefaults.standard.set(reports, forKey: ExerciseSwap.settingsKey)
    }

    /// Android's own list is the one it passes and wins; without one, the core's copy is the base.
    static func report(store: WhoopStore, exerciseId: String, reports: String?, equipment: [String], today: String) async -> Output {
        let base = reports ?? UserDefaults.standard.string(forKey: ExerciseSwap.settingsKey)
        let updated = ExerciseSwap.report(exerciseId, on: today, to: ExerciseSwap.decode(base))
        adopt(ExerciseSwap.encode(updated))
        let library = (try? await store.trainingExercises()) ?? []
        let suggestions = library.first { $0.id == exerciseId }.map {
            ExerciseSwap.suggestions(for: $0, library: library, equipment: Set(equipment.map { $0.lowercased() }),
                                     held: ExerciseSwap.held(updated, today: today))
        } ?? []
        return Output(reports: ExerciseSwap.encode(updated),
                      title: ExerciseSwap.recurring(exerciseId, in: updated, today: today) ? JointPainText.recurring
                                                                                            : JointPainText.offer,
                      suggestions: suggestions.map { [$0.id, ExerciseTitles.title($0)] },
                      library: JointPainText.library, keep: JointPainText.keep)
    }
}

/// `training.equipment`: the equipment in effect today for Android (Q73), the iPhone's
/// `TrainingPreferences.availableEquipment` from the same rule (`EquipmentProfiles.effective`), plus the place words.
enum CoreEquipment {
    struct Output: Encodable {
        var effective: [String]
        var todayPlace: String?
        var places: [[String]]
        var placesTitle: String, todayTitle: String, usual: String, saveHere: String, use: String, nothingSaved: String, note: String
    }

    static func read(usual: [String], profiles: String?, today: String) -> Output {
        let p = EquipmentProfiles.decode(profiles)
        return Output(effective: p.effective(usual: Set(usual.map { $0.lowercased() }), today: today).sorted(),
                      todayPlace: p.override(on: today)?.rawValue,
                      places: EquipmentProfiles.Place.allCases.map { [$0.rawValue, EquipmentPlaceText.name($0),
                                                                     p.equipment($0).map { "\($0.count)" } ?? ""] },
                      placesTitle: EquipmentPlaceText.placesTitle, todayTitle: EquipmentPlaceText.todayTitle,
                      usual: EquipmentPlaceText.usual, saveHere: EquipmentPlaceText.saveHere, use: EquipmentPlaceText.use,
                      nothingSaved: EquipmentPlaceText.nothingSaved, note: EquipmentPlaceText.note)
    }
}
