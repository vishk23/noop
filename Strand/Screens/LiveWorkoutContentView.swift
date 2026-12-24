import SwiftUI
import StrandDesign
import StrandAnalytics

/// Content paging is separate from lifecycle/confirmation modifiers to keep SwiftUI type checking bounded.
struct LiveWorkoutContentView: View {
    enum Page: Hashable { case metrics, zones, elevation, sections }
    @Binding var page: Page
    @EnvironmentObject private var model: AppModel
    let onMinimize: () -> Void
    let onDiscard: () -> Void
    let onSettings: () -> Void
    let onUpcomingPhases: (() -> Void)?

    var body: some View {
        VStack(spacing: NoopMetrics.space3) {
            LiveWorkoutHeader(isPaused: model.activeWorkout?.isPaused == true, onMinimize: onMinimize,
                              onDiscard: onDiscard, onSettings: onSettings, onUpcomingPhases: onUpcomingPhases)
                .screenPadding().padding(.top, NoopMetrics.space2)
            if model.workoutAutomaticallyPaused {
                Label("Automatically paused · move to resume", systemImage: "pause.circle")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary).screenPadding()
            }
            if let test = model.fitnessTest, test.workoutID == model.activeWorkout?.id {
                FitnessTestBanner(test: test).screenPadding()
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let warning = model.workoutWarning, context.date.timeIntervalSince(warning.date) < 8 {
                    Label(warning.text, systemImage: "exclamationmark.circle")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.statusWarningForeground)
                        .screenPadding().accessibilityElement(children: .combine)
                }
            }
            Picker("Workout view", selection: $page) {
                Text("Metrics").tag(Page.metrics)
                Text("Zones").tag(Page.zones)
                if model.activeWorkoutUsesGPS { Text("Elevation").tag(Page.elevation) }
                Text("Laps").tag(Page.sections)
            }
            .pickerStyle(.segmented).screenPadding()
            #if os(iOS)
            TabView(selection: $page) {
                LiveWorkoutMetricsPage().tag(Page.metrics)
                LiveWorkoutZonesPage().tag(Page.zones)
                if model.activeWorkoutUsesGPS { LiveWorkoutElevationPage().tag(Page.elevation) }
                LiveWorkoutSectionsPage().tag(Page.sections)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            #else
            Group {
                switch page {
                case .metrics: LiveWorkoutMetricsPage()
                case .zones: LiveWorkoutZonesPage()
                case .elevation: LiveWorkoutElevationPage()
                case .sections: LiveWorkoutSectionsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        }
    }
}

/// The fitness test inside the workout (Q78): what is left, then the result. The test reads itself; the
/// wearer only walks or runs.
struct FitnessTestBanner: View {
    let test: FitnessTestRun
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space2) {
                Image(systemName: test.finished ? (test.failed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                                : "stopwatch.fill")
                    .foregroundStyle(test.failed ? StrandPalette.statusWarningForeground : StrandPalette.forgeTrainingAccent)
                    .accessibilityHidden(true)
                Text(line(context.date)).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NoopMetrics.space3)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(StrandPalette.surfaceRaised))
            .accessibilityElement(children: .combine)
        }
    }

    private func line(_ now: Date) -> String {
        if let v = test.result { return FitnessTestText.finished(test.kind, v) }
        if test.failed { return test.kind == .walkMile ? FitnessTestText.noPulse : FitnessTestText.noRoute }
        guard let w = model.activeWorkout else { return FitnessTestText.title }
        let paused = w.pausedDuration + (w.pausedAt.map { now.timeIntervalSince($0) } ?? 0)
        switch FitnessFieldTests.progress(kind: test.kind, elapsedSeconds: now.timeIntervalSince(w.start) - paused,
                                          meters: model.gpsRecorder.distanceM, pulse: nil, weightKg: 0, age: 0,
                                          male: false) {
        case .metersLeft(let m): return FitnessTestText.metersLeft(Int(m.rounded()))
        case .secondsLeft(let s): return FitnessTestText.timeLeft(RunTimesText.time(s))
        case .done, .failed: return FitnessTestText.title
        }
    }
}
