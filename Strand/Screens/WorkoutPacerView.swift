import SwiftUI
import StrandDesign
import StrandAnalytics

/// The pacer: a goal time for a distance, compared with measured GPS distance while a workout without intervals
/// runs. Interval plans are picked in the start panel (`IntervalStartPicker`) since 2026-12-13.
struct WorkoutPacerView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WorkoutGuidancePreferences.pacerKey) private var pacer = false
    @AppStorage(WorkoutGuidancePreferences.pacerMetersKey) private var pacerMeters = 5000.0
    @AppStorage(WorkoutGuidancePreferences.pacerSecondsKey) private var pacerSeconds = 1800.0
    @AppStorage(UnitPrefs.systemKey) private var units = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceUnits = ""
    private var system: UnitSystem {
        UnitPrefs.resolveDistance(system: UnitSystem(rawValue: units) ?? .metric, override: distanceUnits)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Pacer", isOn: $pacer)
                    if pacer {
                        Stepper(value: $pacerMeters, in: 1000...100000, step: 1000) {
                            Text(UnitFormatter.distanceFromMeters(pacerMeters, system: system))
                        }
                        Stepper(value: $pacerSeconds, in: 600...21600, step: 60) {
                            Text(WorkoutAnnouncementText.duration(Int(pacerSeconds)))
                        }
                    }
                } footer: {
                    Text("Compares measured GPS distance with your goal time. Separate from interval plans; pauses do not count.")
                }
            }
            .tint(StrandPalette.accent)
            .forgeListBackground()
            .navigationTitle("Pacer")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                if !pacerMeters.isFinite || !(1000...100000).contains(pacerMeters) { pacerMeters = 5000 }
                if !pacerSeconds.isFinite || !(600...21600).contains(pacerSeconds) { pacerSeconds = 1800 }
            }
        }
    }
}
