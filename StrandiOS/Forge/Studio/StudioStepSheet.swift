#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining

// One endurance step (ui-brief.md §6): what kind of step, how long (time, distance, until the heart rate is low, or
// open) and what it aims for. Simple mode offers the seven feelings; Detailed adds zone, pace, heart rate and, for
// cycling and rowing, power. Every change writes through at once; the sheet has only Done.
//
// Analysis migration required: no.

struct StudioStepSheet: View {
    @Binding var step: StudioStep
    let family: PlannedDay.Family
    let detailed: Bool
    @Environment(\.dismiss) private var dismiss

    private typealias LengthKind = StudioStepEdit.LengthKind
    private typealias TargetKind = StudioStepEdit.TargetKind

    private var usesPower: Bool { StudioStepEdit.usesPower(family) }
    private var usesPace: Bool { StudioStepEdit.usesPace(family) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(String(localized: "Step"), selection: $step.role) {
                        ForEach(StudioStep.Role.allCases, id: \.self) { Text(StudioStepText.role($0)).tag($0) }
                    }
                }
                lengthSection
                targetSection
            }
            .scrollContentBackground(.hidden)
            .background(ForgeColor.canvas.ignoresSafeArea())
            .navigationTitle(StudioStepText.role(step.role))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
        }
        .tint(ForgeColor.trainingAccent)
    }

    // MARK: Length

    private var lengthKind: Binding<LengthKind> {
        Binding(get: { StudioStepEdit.lengthKind(step) }, set: { StudioStepEdit.setLengthKind($0, in: &step) })
    }

    private var lengthSection: some View {
        Section(String(localized: "How long")) {
            Picker(String(localized: "How long"), selection: lengthKind) {
                Text(String(localized: "Time")).tag(LengthKind.time)
                Text(String(localized: "Distance")).tag(LengthKind.distance)
                if detailed { Text(String(localized: "Heart rate")).tag(LengthKind.heartRate) }
                Text(String(localized: "Open")).tag(LengthKind.open)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            switch step.length {
            case .seconds(let s):
                Stepper(value: Binding(get: { s }, set: { StudioStepEdit.setSeconds($0, in: &step) }),
                        in: StudioStepEdit.secondsRange, step: StudioStepEdit.secondsStep(s)) {
                    labeled(String(localized: "Duration"), StudioStepText.length(step.length))
                }
            case .meters(let m):
                Stepper(value: Binding(get: { m }, set: { StudioStepEdit.setMeters($0, in: &step) }),
                        in: StudioStepEdit.metersRange, step: StudioStepEdit.metersStep(m)) {
                    labeled(String(localized: "Distance"), StudioStepText.length(step.length))
                }
            case .untilHeartRateBelow(let bpm, let cap):
                Stepper(value: Binding(get: { bpm }, set: { step.length = .untilHeartRateBelow(bpm: $0, maxSeconds: cap) }),
                        in: StudioStepEdit.bpmRange, step: StudioStepEdit.bpmStep) {
                    labeled(String(localized: "Until the pulse is below"), "\(bpm) bpm")
                }
                Stepper(value: Binding(get: { cap }, set: { step.length = .untilHeartRateBelow(bpm: bpm, maxSeconds: $0) }),
                        in: StudioStepEdit.capRange, step: StudioStepEdit.capStep) {
                    labeled(String(localized: "At most"), StudioStepText.length(.seconds(cap)))
                }
            case .open:
                Text(String(localized: "You end this step yourself."))
                    .font(.system(.footnote)).foregroundStyle(ForgeColor.secondary)
            }
        }
    }

    // MARK: Target

    private var targetKind: Binding<TargetKind> {
        Binding(get: { StudioStepEdit.targetKind(step) }, set: { StudioStepEdit.setTargetKind($0, in: &step) })
    }

    private var targetSection: some View {
        Section(String(localized: "Aim")) {
            if detailed {
                Picker(String(localized: "Aim by"), selection: targetKind) {
                    Text(String(localized: "Feeling")).tag(TargetKind.feeling)
                    Text(String(localized: "Zone")).tag(TargetKind.zone)
                    if usesPace { Text(String(localized: "Pace")).tag(TargetKind.pace) }
                    Text(String(localized: "Pulse")).tag(TargetKind.heartRate)
                    if usesPower { Text(String(localized: "Power")).tag(TargetKind.power) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            switch step.target {
            case .zone(let z):
                Picker(String(localized: "Zone"), selection: Binding(get: { z }, set: { step.target = .zone($0) })) {
                    ForEach(1...5, id: \.self) { Text(String(localized: "Zone \($0)")).tag($0) }
                }
            case .pace(let fast, let slow):
                Stepper(value: Binding(get: { fast }, set: { StudioStepEdit.setPaceFast($0, slow: slow, in: &step) }),
                        in: StudioStepEdit.paceFastRange, step: StudioStepEdit.paceStep) {
                    labeled(String(localized: "Fastest"), StudioStepText.pace(fast) + " /km")
                }
                Stepper(value: Binding(get: { slow }, set: { StudioStepEdit.setPaceSlow($0, fast: fast, in: &step) }),
                        in: StudioStepEdit.paceSlowRange, step: StudioStepEdit.paceStep) {
                    labeled(String(localized: "Slowest"), StudioStepText.pace(slow) + " /km")
                }
            case .heartRate(let low, let high):
                Stepper(value: Binding(get: { low }, set: { StudioStepEdit.setHeartLow($0, high: high, in: &step) }),
                        in: StudioStepEdit.heartLowRange) { labeled(String(localized: "From"), "\(low) bpm") }
                Stepper(value: Binding(get: { high }, set: { StudioStepEdit.setHeartHigh($0, low: low, in: &step) }),
                        in: StudioStepEdit.heartHighRange) { labeled(String(localized: "To"), "\(high) bpm") }
            case .power(let low, let high):
                Stepper(value: Binding(get: { low }, set: { StudioStepEdit.setPowerLow($0, high: high, in: &step) }),
                        in: StudioStepEdit.powerLowRange, step: StudioStepEdit.powerStep) { labeled(String(localized: "From"), "\(low) W") }
                Stepper(value: Binding(get: { high }, set: { StudioStepEdit.setPowerHigh($0, low: low, in: &step) }),
                        in: StudioStepEdit.powerHighRange, step: StudioStepEdit.powerStep) { labeled(String(localized: "To"), "\(high) W") }
            default:
                feelingPicker
            }
        }
    }

    /// The seven feelings as a native inline list, the chosen one ticked.
    private var feelingPicker: some View {
        Picker(String(localized: "Feeling"), selection: Binding(
            get: { StudioStepEdit.effort(step) },
            set: { step.target = .effort($0) })) {
            ForEach(StudioEffort.allCases, id: \.self) { effort in
                Text(StudioKind.effortWord(effort)).tag(effort)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(ForgeColor.secondary)
        }
    }
}
#endif
