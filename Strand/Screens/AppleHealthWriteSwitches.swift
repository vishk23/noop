#if os(iOS)
import StrandCore
import StrandDesign
import SwiftUI

/// One switch per kind of data NOOP writes to Apple Health (`HealthWriteKind`), with the plain warning under steps.
struct AppleHealthWriteSwitches: View {
    @EnvironmentObject private var health: HealthKitBridge
    @State private var stepsRefused = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Label("What NOOP writes to Apple Health", systemImage: "square.and.arrow.up")
                .font(NoopVisualStyle.skin == .forge ? SettingsRowFont.value.weight(.semibold) : StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            ForEach(HealthWriteKind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    Row(kind: kind) { await switched(kind, on: $0) }
                    if let note = Self.note(kind) { caption(note) }
                    if kind == .steps, stepsRefused {
                        caption("If you don't see the prompt, enable NOOP under Settings › Health › Data Access & Devices.")
                    }
                }
            }
            caption("Switching something off stops new entries. What is already in Apple Health stays there.")
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func note(_ kind: HealthWriteKind) -> LocalizedStringKey? {
        switch kind {
        case .vitals: "Resting heart rate, heart rate variability, blood oxygen and breathing rate"
        case .steps: "The strap only estimates steps from how your wrist moves, and the number is usually well off. WHOOP 5.0 and MG count them. A WHOOP 4.0 has no step counter, so nothing is written. We do not recommend this, least of all when your iPhone or watch already counts your steps."
        default: nil
        }
    }

    /// The choice, once made, is written at the next sync, which follows at once. Steps ask Apple Health first and
    /// go back off when it says no, so the switch never claims what does not happen.
    private func switched(_ kind: HealthWriteKind, on: Bool) async {
        if kind == .steps { stepsRefused = false }
        guard on else { return }
        if kind == .steps, await !health.allowWritingSteps() {
            UserDefaults.standard.set(false, forKey: kind.storageKey)
            stepsRefused = true
            return
        }
        await health.sync()
    }

    private struct Row: View {
        let kind: HealthWriteKind
        let switched: (Bool) async -> Void
        @AppStorage private var isOn: Bool

        init(kind: HealthWriteKind, switched: @escaping (Bool) async -> Void) {
            self.kind = kind
            self.switched = switched
            _isOn = AppStorage(wrappedValue: kind.isOnByDefault, kind.storageKey)
        }

        var body: some View {
            Toggle(isOn: Binding(get: { isOn }, set: { on in
                isOn = on
                Task { await switched(on) }
            })) {
                Text(title).font(SettingsRowFont.value).foregroundStyle(StrandPalette.textPrimary)
            }
            .tint(StrandPalette.accent)
        }

        private var title: LocalizedStringKey {
            switch kind {
            case .sleep: "Sleep"
            case .heartRate: "Heart rate"
            case .vitals: "Night values"
            case .workouts: "Workouts"
            case .weight: "Weight"
            case .steps: "Steps"
            }
        }
    }
}
#endif
