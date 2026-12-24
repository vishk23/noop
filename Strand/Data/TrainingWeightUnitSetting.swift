import SwiftUI

// App-only on purpose: `TrainingPreferences.swift` is also compiled into the Android core, which has no SwiftUI.

/// The training weight unit as a view observes it: re-renders when either the Settings › Training choice
/// or the app's unit system changes, and resolves both through `TrainingPreferences.resolveWeightUnit`.
struct TrainingWeightUnitSetting: DynamicProperty {
    @AppStorage(TrainingPreferences.weightUnitKey) var storedRaw = ""
    @AppStorage(UnitPrefs.systemKey) var systemRaw = UnitSystem.metric.rawValue

    var unit: TrainingWeightUnit {
        TrainingPreferences.resolveWeightUnit(storedRaw: storedRaw, systemRaw: systemRaw)
    }
}
