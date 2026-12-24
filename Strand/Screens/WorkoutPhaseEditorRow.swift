import SwiftUI
import StrandDesign
import StrandAnalytics

struct WorkoutPhaseEditorRow: View {
    @Binding var phase: WorkoutGuidance.Phase
    let gpsEnabled: Bool
    @State private var usesDistance: Bool
    @State private var amount: Double
    @AppStorage(UnitPrefs.systemKey) private var units = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceUnits = ""
    private var system: UnitSystem {
        UnitPrefs.resolveDistance(system: UnitSystem(rawValue: units) ?? .metric, override: distanceUnits)
    }

    init(phase: Binding<WorkoutGuidance.Phase>, gpsEnabled: Bool) {
        _phase = phase
        self.gpsEnabled = gpsEnabled
        _usesDistance = State(initialValue: phase.wrappedValue.meters != nil)
        _amount = State(initialValue: phase.wrappedValue.meters ?? phase.wrappedValue.seconds ?? 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Picker("Phase", selection: $phase.kind) {
                Text("Warm-up").tag(WorkoutGuidance.Phase.Kind.warmup)
                Text("Work interval").tag(WorkoutGuidance.Phase.Kind.work)
                Text("Recovery interval").tag(WorkoutGuidance.Phase.Kind.recovery)
                Text("Cool-down").tag(WorkoutGuidance.Phase.Kind.cooldown)
            }
            if gpsEnabled || usesDistance {
                Picker("Phase target", selection: $usesDistance) {
                    Text("Duration").tag(false)
                    Text("Distance").tag(true).disabled(!gpsEnabled)
                }.pickerStyle(.segmented)
            }
            Picker("Heart-rate zone", selection: $phase.targetZone) {
                Text("No zone").tag(Int?.none)
                ForEach(1...5, id: \.self) { z in Text("Zone \(z)").tag(Int?.some(z)) }
            }
            Toggle("Pace target", isOn: Binding(
                get: { phase.targetPace != nil },
                set: { on in phase.targetPace = on ? Self.paceRange(around: 360) : nil }))
            if let pace = phase.targetPace {
                // One stepper for the middle of the range; the range reaches 10 seconds either way of it.
                Stepper(value: Binding(get: { (pace.fastSecPerKm + pace.slowSecPerKm) / 2 },
                                       set: { phase.targetPace = Self.paceRange(around: $0) }),
                        in: 180...900, step: 5) {
                    Text(WorkoutGuidanceText.paceRange(pace, system: system))
                        .font(StrandFont.subhead).monospacedDigit()
                }
            }
            Stepper(value: $amount, in: usesDistance ? 50...10000 : 30...3600, step: usesDistance ? 50 : 30) {
                Text(usesDistance ? UnitFormatter.distanceFromMeters(amount, system: system) : ActiveWorkoutClock.clock(Int(amount)))
                    .font(StrandFont.headline).monospacedDigit()
            }
        }
        .onChangeCompat(of: usesDistance) { _ in
            amount = usesDistance ? 400 : 60
            updatePhase()
        }
        .onChangeCompat(of: amount) { _ in updatePhase() }
    }

    /// A pace range 10 seconds per kilometre either way of `middle`.
    static func paceRange(around middle: Double) -> WorkoutGuidance.PaceTarget {
        .init(fastSecPerKm: middle - 10, slowSecPerKm: middle + 10)
    }

    private func updatePhase() {
        phase.seconds = usesDistance ? nil : amount
        phase.meters = usesDistance ? amount : nil
    }
}
