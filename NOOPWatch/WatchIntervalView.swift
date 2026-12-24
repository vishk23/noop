import SwiftUI
import StrandDesign

// MARK: - WatchIntervalView — silent haptic HIIT, on the wrist
//
// The watch-native interval timer (the phone folded its own into workouts on 2026-12-13). Same
// model: a WORK / REST state machine over a number of rounds with the session total derived from
// work*rounds + rest*(rounds-1). The difference is where the buzz lands. On the phone the strap (or the
// phone's own Taptic engine) cues the transitions; here the watch IS on your wrist, so we fire WatchKit
// haptics through StrandHaptic at every WORK<->REST flip and round change. Train hands-free and let the
// wrist tell you when to switch, never looking at the face.
//
// Defaults match the phone: 30s work / 15s rest / 8 rounds. Scaled for the watch: one big countdown ring
// is the whole screen (flat track + solid phase-tinted arc) with the WORK/REST word, the SF-Rounded
// seconds and the round x/N inside it, and compact Start/Pause + Reset below. Work, rest and rounds are
// set behind the toolbar button, each on its own page with the Digital Crown, so the face stays a ring.
struct WatchIntervalView: View {

    // Cross-lane contract: a no-arg init, fully self-contained.
    init() {}

    // MARK: Config (the phone's defaults; changed in Setup while nothing runs)

    /// Doubles because the crown stepper binds a Double; read through the Int accessors below.
    @State private var workSetting: Double = 30
    @State private var restSetting: Double = 15
    @State private var roundsSetting: Double = 8
    @State private var showingSetup = false

    private var workSeconds: Int { Int(workSetting) }
    private var restSeconds: Int { Int(restSetting) }
    private var rounds: Int { Int(roundsSetting) }

    // MARK: Run state

    private enum Phase {
        case work, rest, done
        var label: String {
            switch self {
            case .work: return String(localized: "WORK")
            case .rest: return String(localized: "REST")
            case .done: return String(localized: "DONE")
            }
        }
    }

    @State private var phase: Phase = .work
    @State private var currentRound = 1
    @State private var remaining = 30      // whole seconds left in the current phase, as displayed
    @State private var running = false
    @State private var started = false     // anything has run since the last reset
    /// When the current phase ends while running. Remaining time is read off this deadline instead of
    /// counted down tick by tick, so a dimmed wrist or a late wake-up never stretches a phase.
    @State private var phaseEnd: Date?

    // MARK: Derived

    private var phaseDuration: Int {
        switch phase {
        case .work: return max(1, workSeconds)
        case .rest: return max(1, restSeconds)
        case .done: return 1
        }
    }

    /// 0...1 progress through the current interval.
    private var intervalProgress: Double {
        guard phaseDuration > 0 else { return 0 }
        let done = Double(phaseDuration - remaining)
        return min(1, max(0, done / Double(phaseDuration)))
    }

    /// The active phase's reset token: WORK uses the Effort colour, REST the Rest colour, DONE the
    /// positive green. Tints the flat ring arc, the phase word and the primary button (no glow).
    private var phaseColor: Color {
        switch phase {
        case .work: return ForgeWatchPalette.effort
        case .rest: return ForgeWatchPalette.rest
        case .done: return ForgeWatchPalette.positive
        }
    }

    private var isFinished: Bool { phase == .done }

    // MARK: Body

    var body: some View {
        // The countdown ring is the page: phase word, seconds and round all live inside it, the title sits
        // in the system bar, and one compact control row closes the face. The ring sizes itself to the
        // space the controls leave, so Start/Pause + Reset stay on screen from 40 mm up to an Ultra.
        VStack(spacing: 12) {
            heroRing
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            controls
        }
        .scenePadding(.horizontal)
        .navigationTitle("Intervals")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Setup", systemImage: "slider.horizontal.3") { showingSetup = true }
                    .disabled(started)
            }
        }
        .sheet(isPresented: $showingSetup) { setupSheet }
        // A new setting starts the next session from its first round with the new lengths.
        .onChange(of: workSetting) { if !started { resetToStart() } }
        .onChange(of: restSetting) { if !started { resetToStart() } }
        .onChange(of: roundsSetting) { if !started { resetToStart() } }
        .task(id: running) {
            guard running else { return }
            while running, !Task.isCancelled {
                tick(now: Date())
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    // MARK: Hero ring — the countdown

    /// Flat phase-progress ring (visible track + solid reset-token arc, no glow) with the phase, the
    /// countdown and the round centred. Track and arc share one stroke so the arc sits on its track.
    private var heroRing: some View {
        let fraction = isFinished ? 1 : intervalProgress
        return WatchDial(fraction: fraction, color: phaseColor, trackColor: phaseColor.opacity(0.22)) { diameter in
            VStack(spacing: 0) {
                Text(phase.label)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(phaseColor)
                Text(isFinished ? "✓" : "\(remaining)")
                    .font(ForgeWatchPalette.Font.dial(diameter))
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .contentTransition(.numericText(countsDown: true))
                roundLabel
            }
            .lineLimit(1)
        }
        .animation(.snappy, value: fraction)
        .animation(.snappy, value: remaining)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFinished ? String(localized: "Session done")
                                        : String(localized: "\(remaining) seconds remaining in \(phase.label)"))
        .accessibilityValue(String(localized: "Round \(min(currentRound, rounds)) of \(rounds)"))
    }

    /// "n / N" under the countdown.
    private var roundLabel: some View {
        HStack(spacing: 2) {
            Text("\(min(currentRound, rounds))")
                .foregroundStyle(ForgeWatchPalette.primaryText)
            Text("/ \(rounds)")
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
        }
        .font(ForgeWatchPalette.Font.caption)
    }

    // MARK: Setup — work, rest and rounds, each on a crown page

    private var setupSheet: some View {
        NavigationStack {
            List {
                setupRow(title: String(localized: "Work"), value: $workSetting, range: 5...600, step: 5,
                         color: ForgeWatchPalette.effort) { String(localized: "\(Int($0)) s") }
                setupRow(title: String(localized: "Rest"), value: $restSetting, range: 5...600, step: 5,
                         color: ForgeWatchPalette.rest) { String(localized: "\(Int($0)) s") }
                setupRow(title: String(localized: "Rounds"), value: $roundsSetting, range: 1...50, step: 1,
                         color: ForgeWatchPalette.primaryText) { "\(Int($0))" }
            }
            .navigationTitle("Setup")
        }
    }

    private func setupRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                          color: Color, format: @escaping (Double) -> String) -> some View {
        NavigationLink {
            VStack(spacing: 8) {
                Text(title)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(color)
                WatchCrownStepper(value: value, range: range, step: step, color: color, format: format)
            }
            .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        } label: {
            HStack {
                Text(title)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(color)
            }
        }
    }

    // MARK: Controls — Start/Pause + Reset

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                if isFinished { resetToStart() }
                toggleRunning()
            } label: {
                Label(running ? String(localized: "Pause")
                              : (isFinished ? String(localized: "Restart") : String(localized: "Start")),
                      systemImage: running ? "pause.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.watchAction(phaseColor))

            Button("Reset", systemImage: "arrow.counterclockwise", action: stopAndReset)
                .labelStyle(.iconOnly)
                .frame(width: ForgeWatchPalette.Metrics.actionHeight)
                .buttonStyle(.watchAction(ForgeWatchPalette.primaryText, filled: false))
                .disabled(!started)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Timer logic (reimplemented to match the phone's parameters)

    private func tick(now: Date) {
        guard running, !isFinished, let end = phaseEnd else { return }
        let left = max(0, Int(end.timeIntervalSince(now).rounded(.up)))
        // 3-2-1 countdown tick on the last seconds of the current phase — a light wrist tap.
        if left < remaining, remaining <= 3 {
            StrandHaptic.selection.play()
        }
        remaining = left
        if left == 0 { advancePhase(from: end) }
    }

    /// Move to the next phase. The next deadline is laid from the previous one, not from "now", so the
    /// session total stays exact however late this tick ran.
    private func advancePhase(from end: Date) {
        switch phase {
        case .work:
            if currentRound >= rounds {
                // Last work block finished → session complete.
                finishSession()
            } else {
                // Into rest — a soft single cue.
                phase = .rest
                remaining = max(1, restSeconds)
                phaseEnd = end.addingTimeInterval(TimeInterval(remaining))
                StrandHaptic.light.play()
            }
        case .rest:
            // Rest done → next round's work — a strong cue so you feel it without looking.
            currentRound += 1
            phase = .work
            remaining = max(1, workSeconds)
            phaseEnd = end.addingTimeInterval(TimeInterval(remaining))
            StrandHaptic.commit.play()
        case .done:
            break
        }
    }

    private func finishSession() {
        withAnimation(.snappy) {
            phase = .done
            remaining = 0
            running = false
            phaseEnd = nil
        }
        StrandHaptic.success.play()         // long completion cue
    }

    private func toggleRunning() {
        if isFinished { return }
        if running {
            // Freeze the displayed seconds; resuming lays a fresh deadline from them.
            running = false
            phaseEnd = nil
        } else {
            // Starting fresh from a clean reset → fire the opening WORK cue, like the phone does.
            if !started { StrandHaptic.commit.play() }
            started = true
            phaseEnd = Date().addingTimeInterval(TimeInterval(remaining))
            running = true
        }
    }

    private func stopAndReset() {
        running = false
        resetToStart()
    }

    /// Reset run state back to round 1 / start of work, using current config.
    private func resetToStart() {
        phase = .work
        currentRound = 1
        remaining = max(1, workSeconds)
        phaseEnd = nil
        started = false
    }
}

#if DEBUG
#Preview("Watch Interval") {
    NavigationStack { WatchIntervalView() }
}
#endif
