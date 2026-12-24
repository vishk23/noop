import SwiftUI
import StrandAnalytics
import StrandCore
import StrandDesign
import StrandTraining

// MARK: - Training Load phase 2 on the Apple screens
//
// One advice card, one "enough?" card, the Lab card and the settings, drawn from `Repository.trainingGuidance`
// (docs/fork/TRAINING_LOAD_PLAN.md §8). Today, the Training tab and Training Load show the same cards, so the
// advice can never read two ways (Q5).

/// Today's advice: the stance, its reason, the offers and the rating to ask for.
struct TrainingAdviceCard: View {
    @EnvironmentObject private var repo: Repository
    let guidance: TrainingGuidanceReader.Snapshot
    var showOffers = true
    /// Off where the page already lists today's planned session (the Training tab's plan card).
    var showPlanned = true
    /// Off where the words of the advice are said in Momentum instead (the Training tab): the card then keeps
    /// only what can be acted on here, moving a planned session and answering "How was yesterday?".
    var showAdvice = true
    /// Off where "How was yesterday?" opens as a sheet from a notification or the inbox instead (the Training tab).
    var showYesterday = true

    private var hasActions: Bool {
        guidance.movablePlan != nil || (showYesterday && guidance.askYesterday && guidance.askRating != nil)
    }

    var body: some View {
        let advice = guidance.advice
        if showAdvice || hasActions { card(advice) }
    }

    private func card(_ advice: MorningAdviceReading) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
              if showAdvice {
                Text(TrainingGuidanceText.overline).strandOverline()
                HStack(spacing: NoopMetrics.space2) {
                    Image(systemName: TrainingGuidanceText.symbol(advice.stance))
                        .font(.system(.title3, weight: .semibold))
                        .foregroundStyle(color(advice.stance))
                        .accessibilityHidden(true)
                    Text(TrainingGuidanceText.headline(advice))
                        .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                }
                Text(TrainingGuidanceText.reason(advice))
                    .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if advice.state == .done {
                    Text(TrainingGuidanceText.doneLine).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
                if advice.ateTooLittle {
                    Text(TrainingGuidanceText.ateTooLittle).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
              }
                let offers = guidance.offers.filter { offer in
                    if case .planned = offer { return showPlanned }
                    return true
                }
                if showAdvice && showOffers && !offers.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(offers.enumerated()), id: \.offset) { _, offer in
                            Label(TrainingGuidanceText.offer(offer), systemImage: TrainingGuidanceText.offerSymbol(offer))
                                .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        }
                    }
                }
                if let move = guidance.movablePlan {
                    // Q17, Q27: a planned session against the advice, moved only on a tap.
                    Text(TrainingGuidanceText.easierFits(move.title)).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Button(TrainingGuidanceText.moveToTomorrow) {
                        CoachPlanStore.shared.reschedule(move.id, toDay: move.tomorrow)
                        Task { await repo.refreshTrainingGuidance() }
                    }
                    .font(StrandFont.subhead)
                }
                // "How was yesterday?" (Q72): effort and soreness in one card, off in Simple.
                if showYesterday, guidance.askYesterday, let ask = guidance.askRating { YesterdayCheckCard(ask: ask) }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func color(_ stance: AdviceStance) -> Color {
        switch stance {
        case .push: return StrandPalette.statusPositive
        case .steady: return StrandPalette.accent
        case .easy: return StrandPalette.statusWarning
        case .rest: return StrandPalette.statusCritical
        }
    }
}

/// "Enough this week?" against the focus target (Q6, Q20, Q33).
struct TrainingEnoughCard: View {
    let guidance: TrainingGuidanceReader.Snapshot
    /// The counting rule sits behind the info button: open in the flow it was the longest text on the Training
    /// tab and pushed the week's goals down (design critique 2026-11-28).
    @State private var showsRule = false

    var body: some View {
        if let week = guidance.thisWeek {
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(TrainingGuidanceText.enoughTitle).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                        Spacer(minLength: 8)
                        Button { withAnimation(.snappy) { showsRule.toggle() } } label: {
                            Image(systemName: showsRule ? "info.circle.fill" : "info.circle")
                                .font(.body).foregroundStyle(StrandPalette.textSecondary)
                                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, -12)
                        .accessibilityLabel(Text("What this means"))
                    }
                    ProgressView(value: min(1, Double(week.equivalentMinutes) / Double(max(1, week.target.minutesLow))))
                        .tint(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text(TrainingGuidanceText.minutesLine(week)).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                    Text(TrainingGuidanceText.strengthLine(week)).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                    ForEach([TrainingGuidanceText.everydayLine(week), TrainingGuidanceText.ratedLine(week)].compactMap { $0 },
                            id: \.self) { line in
                        Text(line).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    }
                    if guidance.carried {
                        Text(TrainingGuidanceText.carried).font(StrandFont.caption).foregroundStyle(StrandPalette.statusPositive)
                    }
                    if week.target.balanceHint {
                        Text(TrainingGuidanceText.balanceHint).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    }
                    if showsRule {
                        Text(TrainingGuidanceText.enoughCaption).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// The training settings in one sheet (design round 2026-12-02), opened from the Training tab's tools: focus with
/// its name beside it, Simple or Detailed, the pulse, the morning advice, the Lab and health and safety. They used
/// to sit at the end of Training Load as two cards whose focus picker showed only its value.
struct TrainingSettingsSheet: View {
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrainingGuidancePrefs.focusKey) private var focusRaw = ""
    @AppStorage(TrainingGuidancePrefs.pulseUnreliableKey) private var pulseUnreliable = false
    @AppStorage(TrainingGuidancePrefs.morningAdviceKey) private var morningAdvice = false
    @AppStorage(TrainingGuidancePrefs.labInstrumentsKey) private var labInstruments = false
    @AppStorage(TrainingDetailMode.settingKey) private var modeRaw = ""
    @State private var safety = TrainingSafetyPrefs.load()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TrainingFocusPicker(focusRaw: $focusRaw)
                } footer: {
                    Text(TrainingGuidanceText.focusCaption)
                }
                Section {
                    Picker(TrainingFlagshipText.modeTitle, selection: Binding(
                        get: { repo.trainingGuidance?.detailMode ?? (TrainingDetailMode(rawValue: modeRaw) ?? .detailed) },
                        set: { modeRaw = $0.rawValue; Task { await repo.refreshTrainingGuidance() } })) {
                        ForEach(TrainingDetailMode.allCases, id: \.self) { Text(TrainingFlagshipText.modeName($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(TrainingFlagshipText.modeTitle)
                } footer: {
                    Text(TrainingFlagshipText.modeCaption)
                }
                Section {
                    // The wearer's own interval templates (owner 2026-12-12); the start panel picks among them.
                    NavigationLink(IntervalText.templatesTitle) { IntervalTemplatesView() }
                }
                Section {
                    Toggle(TrainingGuidanceText.pulseTitle, isOn: $pulseUnreliable)
                } footer: {
                    Text(TrainingGuidanceText.pulseCaption)
                }
                Section {
                    Toggle(TrainingGuidanceText.morningTitle, isOn: $morningAdvice)
                } footer: {
                    Text(TrainingGuidanceText.morningCaption)
                }
                Section {
                    Toggle(TrainingGuidanceText.labTitle, isOn: $labInstruments)
                } footer: {
                    Text(TrainingGuidanceText.labCaption)
                }
                Section {
                    Picker(TrainingFlagshipText.pregnancy, selection: Binding(
                        get: { safety.lifeState },
                        set: { state in
                            TrainingSafetyPrefs.change(repo: repo) {
                                $0.lifeState = state
                                $0.lifeStateSince = state == .none ? nil : Repository.localDayKey(Date())
                            }
                            safety = TrainingSafetyPrefs.load()
                        })) {
                        Text(TrainingFlagshipText.notPregnant).tag(TrainingSafety.LifeState.none)
                        Text(TrainingFlagshipText.pregnant).tag(TrainingSafety.LifeState.pregnant)
                        Text(TrainingFlagshipText.afterBirth).tag(TrainingSafety.LifeState.postpartum)
                    }
                    answer(TrainingFlagshipText.knownCondition, value: safety.knownCondition) { v in
                        TrainingSafetyPrefs.change(repo: repo) { $0.knownCondition = v }
                    }
                } header: {
                    Text(TrainingFlagshipText.healthAndSafety)
                } footer: {
                    Text(TrainingFlagshipText.knownConditionCaption)
                }
                Section {
                    answer(TrainingFlagshipText.pulseQuestionTitle, value: safety.pulseMedication) { v in
                        TrainingSafetyPrefs.change(repo: repo) { $0.pulseMedication = v }
                    }
                } footer: {
                    Text(TrainingFlagshipText.pulseCaption)
                }
            }
            .navigationTitle(TrainingFlagshipText.trainingSettings)
            // In the Forge look the sheet sits on the warm canvas like the pages behind it, not on the system grey.
            .scrollContentBackground(NoopVisualStyle.skin == .forge ? .hidden : .automatic)
            .background { if NoopVisualStyle.skin == .forge { NoopVisualStyle.canvas.ignoresSafeArea() } }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(TrainingGuidanceText.done) { dismiss() } }
            }
        }
        .onChangeCompat(of: focusRaw) { _ in Task { await repo.refreshTrainingGuidance() } }
        .onChangeCompat(of: pulseUnreliable) { _ in Task { await repo.refreshTrainingGuidance() } }
    }

    private func answer(_ title: String, value: Bool?, set: @escaping (Bool?) -> Void) -> some View {
        Picker(title, selection: Binding(get: { value.map { $0 ? 1 : 0 } ?? -1 },
                                         set: { v in set(v < 0 ? nil : v == 1); safety = TrainingSafetyPrefs.load() })) {
            Text(TrainingFlagshipText.notAnswered).tag(-1)
            Text(TrainingFlagshipText.yes).tag(1)
            Text(TrainingFlagshipText.no).tag(0)
        }
    }
}

/// The focus with its name beside the value, the one picker both sheets use.
struct TrainingFocusPicker: View {
    @Binding var focusRaw: String

    var body: some View {
        Picker(TrainingGuidanceText.focusTitle, selection: $focusRaw) {
            Text(TrainingGuidanceText.focus(nil)).tag("")
            ForEach(TrainingFocus.allCases, id: \.self) { f in
                Text(TrainingGuidanceText.focus(f)).tag(f.rawValue)
            }
        }
    }
}

/// "Enough this week", opened (design round 2026-12-02): where the week's target comes from (the WHO, the focus or
/// the wearer's own goal) and the two ways to change it, the focus and an own weekly goal.
struct TrainingWeeklyGoalSheet: View {
    let target: EnoughTarget
    let focus: TrainingFocus
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrainingGuidancePrefs.focusKey) private var focusRaw = ""
    @State private var own: Bool
    @State private var minutes: Int
    @State private var strengthDays: Int

    init(target: EnoughTarget, focus: TrainingFocus) {
        self.target = target
        self.focus = focus
        let goal = OwnWeeklyGoal.decode(UserDefaults.standard.string(forKey: OwnWeeklyGoal.settingsKey))
        _own = State(initialValue: !goal.isEmpty)
        _minutes = State(initialValue: goal.minutes ?? target.minutesLow)
        _strengthDays = State(initialValue: goal.strengthDays ?? target.strengthDaysLow)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(TrainingGuidanceText.activeMinutesLabel) {
                        Text(String(localized: "\(target.minutesLow) min"))
                    }
                    LabeledContent(TrainingGuidanceText.strengthDaysLabel) {
                        Text(verbatim: "\(target.strengthDaysLow)")
                    }
                } footer: {
                    Text(TrainingGuidanceText.targetSource(target, focus: focus))
                }
                Section {
                    TrainingFocusPicker(focusRaw: $focusRaw)
                } footer: {
                    Text(TrainingGuidanceText.focusCaption)
                }
                Section {
                    Toggle(TrainingGuidanceText.ownGoalToggle, isOn: $own.animation())
                    if own {
                        Stepper(TrainingGuidanceText.ownMinutes(minutes), value: $minutes,
                                in: OwnWeeklyGoal.minutesRange, step: OwnWeeklyGoal.minutesStep)
                        Stepper(TrainingGuidanceText.ownStrengthDays(strengthDays), value: $strengthDays,
                                in: OwnWeeklyGoal.strengthDaysRange)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(TrainingGuidanceText.ownGoalCaption)
                        Text(TrainingGuidanceText.enoughCaption)
                    }
                }
            }
            .navigationTitle(TrainingGuidanceText.weeklyGoalTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(TrainingFlagshipText.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(TrainingGuidanceText.done) { save(); dismiss() }
                }
            }
        }
        .onChangeCompat(of: focusRaw) { _ in Task { await repo.refreshTrainingGuidance() } }
    }

    private func save() {
        let goal = own ? OwnWeeklyGoal(minutes: minutes, strengthDays: strengthDays) : OwnWeeklyGoal()
        if let raw = goal.encoded() {
            UserDefaults.standard.set(raw, forKey: OwnWeeklyGoal.settingsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: OwnWeeklyGoal.settingsKey)
        }
        Task { await repo.refreshTrainingGuidance() }
    }
}

/// The Lab markers (Q19, Q35): what each reads and how far its check has come. Never a verdict.
struct TrainingInstrumentsCard: View {
    @EnvironmentObject private var repo: Repository
    @State private var snapshot: TrainingInstrumentsReader.Snapshot?

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Text(TrainingGuidanceText.labTitle).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                if let s = snapshot {
                    row("cadence", s.cadence)
                    row("recovery", s.recovery)
                    row("pace", s.pace)
                    Text(TrainingGuidanceText.everydayFitness).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ProgressView()
                }
            }
        }
        .task {
            guard let store = await repo.storeHandle() else { return }
            let options = await repo.trainingGuidanceOptions()
            snapshot = await TrainingInstrumentsReader.read(
                reader: repo.storeReader(store), maxHR: options.maxHR,
                dismissedWorkoutSpans: options.dismissedWorkoutSpans, firstWeekday: options.firstWeekday,
                appleVO2Weekly: [], days: repo.days)
        }
    }

    private func row(_ kind: String, _ i: TrainingInstrumentsReader.Instrument) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TrainingGuidanceText.instrumentTitle(kind)).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
            Text(TrainingGuidanceText.direction(i.reading.direction)).font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textSecondary)
            Text(TrainingGuidanceText.check(passes: i.check?.passes ?? false, pairs: i.check?.pairs))
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
        }
    }
}
