import SwiftUI
import StrandDesign
import StrandTraining
import StrandCore

/// "Build a plan": a few cards, then the plan as a board that every answer rebuilds live (strength planner,
/// 2026-12-07). The cards ask only what the app cannot answer from what it already knows; from the point
/// `PlanIntake` names the plan grows beside them. Every question the old form asked is a lever on the board.
/// With `adjusting` it opens a saved plan straight on the board ("Adjust", round 2) and saves over it.
///
/// The work is `PlanBuilder` in the core, so this screen asks questions and shows a result and decides nothing.
/// Android asks the same questions and gets the same plan.
struct TrainingPlanBuilderView: View {
    @ObservedObject var model: TrainingHubModel
    /// A saved plan to change on the board instead of building a new one.
    var adjusting: TrainingProgram? = nil
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Called with the plan that was saved, so the caller can open it.
    var onSaved: (TrainingProgram) -> Void = { _ in }

    @StateObject private var state = PlanBuilderState()
    /// The card on screen; past the last card the board shows.
    @State private var step = 0
    @State private var saving = false
    @State private var talking = false
    @AppStorage(CoachFeaturePrefs.enabledKey) private var coachEnabled = false

    private static let top = "plan-builder-top"
    private var cards: [PlanIntake.Card] { state.path.cards }
    private var onBoard: Bool { step >= cards.count }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            Color.clear.frame(height: 0).id(Self.top)
            VStack(alignment: .leading, spacing: NoopMetrics.space6) {
                if onBoard {
                    board
                } else {
                    progress
                    if step == 0, coachEnabled, coach.toolCallingActive, adjusting == nil { coachEntry.padding(.horizontal, NoopMetrics.space5) }
                    PlanIntakeCard(card: cards[step], index: step, count: cards.count, state: state)
                        .padding(.horizontal, NoopMetrics.space5)
                        .id(cards[step])
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)))
                }
            }
            .padding(.vertical, NoopMetrics.space4)
        }
        // Each card starts at its top, not where the last one was left.
        .onChangeCompat(of: step) { _ in proxy.scrollTo(Self.top, anchor: .top) }
        }
        .forgeScreenBackground()
        .safeAreaInset(edge: .bottom) { if !onBoard { footer } }
        .navigationTitle(onBoard ? Text(adjusting == nil ? PlanBoardText.boardTitle : PlanBoardText.adjustTitle)
                                 : Text("Build a plan"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if onBoard {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(follow: adjusting?.isActive ?? false) }
                        .disabled(saving || state.draft?.routines.isEmpty != false)
                }
            }
        }
        .task {
            // Native and imported sessions alike, the same days the Android core reads.
            var saved: (program: TrainingProgram, routines: [TrainingRoutine])?
            if let adjusting {
                saved = (adjusting, await repo.nativeTrainingRoutines(programId: adjusting.id))
            }
            state.start(exercises: model.exercises, sessionDays: model.resolvedHistory.sessionDays, adjusting: saved)
            if adjusting != nil { step = cards.count }
            state.setEndurance(await enduranceDays())
        }
        .coachCover(isPresented: $talking, coach: coach, halfSheet: true)
        .onChangeCompat(of: talking) { open in if !open { state.reloadBrief() } }
    }

    /// The run and walk plans' days in this week (`PlanEndurance`), which the planner keeps leg days away from.
    private func enduranceDays() async -> [TrainingWeekday: Bool] {
        guard let store = await repo.storeHandle() else { return [:] }
        let today = Repository.localDayKey(Date())
        let first = PlannedWeek.weekStart(containing: today, weekStart: model.plan.weekStartsOn)
        var days: [PlannedDay] = []
        for source in [PlannedDay.Source.runPlan, .walkPlan] {
            days += (try? await store.plannedDays(from: first, to: PlannedWeek.addDays(first, 6), source: source)) ?? []
        }
        return PlanEndurance.days(days)
    }

    // MARK: The coach

    /// "Tell the coach about you" (K1): the chat opens with a sentence to finish; what the coach hears comes back as
    /// the cards' answers (`propose_strength_plan`). Only while the coach is on and its provider takes tools: without
    /// them the request carries no `propose_strength_plan`, and the cards could never fill.
    private var coachEntry: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Button {
                // A chat of its own: appended to the last thread, the planner talk read as part of an old talk and the
                // coach answered that one (photo round 2026-12-08). Reused when it is still empty.
                coach.newConversation()
                coach.pendingComposerText = PlanBoardText.tellCoachPrompt + " "
                talking = true
            } label: {
                HStack(spacing: NoopMetrics.space3) {
                    PlanOrb(symbol: "bubble.left.and.text.bubble.right.fill", tint: StrandPalette.metricPurple, size: 40)
                    VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                        Text(PlanBoardText.tellCoach)
                            .font(.system(.headline, design: .rounded)).foregroundStyle(StrandPalette.textPrimary)
                        Text(state.brief == nil ? PlanBoardText.tellCoachCaption : PlanBoardText.coachFilled)
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .padding(NoopMetrics.space4)
                .background(StrandPalette.metricPurple.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            Text(PlanBoardText.coachDataLine).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: The way

    /// A short bar per card in that card's colour, so the way is visibly short and each step its own.
    private var progress: some View {
        HStack(spacing: NoopMetrics.space1) {
            ForEach(cards.indices, id: \.self) { i in
                Capsule()
                    .fill(i <= step ? AnyShapeStyle(PlanTint.card(cards[i]).gradient)
                                    : AnyShapeStyle(StrandPalette.surfaceRaised))
                    .frame(height: i == step ? 6 : 4)
            }
        }
        .frame(height: 6)
        .padding(.horizontal, NoopMetrics.space5)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: step)
        .accessibilityElement()
        .accessibilityLabel(Text(PlanBoardText.stepOf(step + 1, cards.count)))
    }

    private var footer: some View {
        VStack(spacing: NoopMetrics.space3) {
            // The plan grows beside the cards once there is enough to build it from.
            if step >= state.path.planVisibleAfter, let draft = state.draft, !draft.routines.isEmpty {
                // Words only: the week card above already draws the days, so a second strip here would repeat it.
                HStack(spacing: NoopMetrics.space2) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(PlanTint.accent.gradient))
                    Text(PlanBoardText.planSoFar(days: draft.routines.count, exercises: state.exerciseCount))
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .contentTransition(.numericText())
                }
                .padding(.leading, NoopMetrics.space1).padding(.trailing, NoopMetrics.space4)
                .padding(.vertical, NoopMetrics.space1)
                .background(StrandPalette.surfaceRaised, in: Capsule())
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: NoopMetrics.space3) {
                if step > 0 {
                    Button { go(step - 1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(StrandPalette.textPrimary)
                            .frame(width: 56, height: 56)
                            .background(StrandPalette.surfaceRaised, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(PlanBoardText.backButton))
                }
                // The whole width is the button, so a thumb anywhere on it moves on.
                Button { go(step + 1) } label: {
                    HStack(spacing: NoopMetrics.space2) {
                        Text(step == cards.count - 1 ? PlanBoardText.showPlan : PlanBoardText.next)
                        Image(systemName: step == cards.count - 1 ? "sparkles" : "arrow.right")
                    }
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(PlanTint.accent.gradient))
                    .shadow(color: PlanTint.accent.opacity(0.35), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, NoopMetrics.space5)
        .padding(.top, NoopMetrics.space3)
        .padding(.bottom, NoopMetrics.space2)
        .background(alignment: .top) {
            // A soft fade instead of a hard bar, so the card scrolls away under the buttons.
            Rectangle().fill(.regularMaterial)
                .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top,
                                     endPoint: .init(x: 0.5, y: 0.3)))
                .padding(.top, -NoopMetrics.space6)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func go(_ next: Int) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.88)) {
            step = min(max(0, next), cards.count)
        }
    }

    // MARK: The board

    /// The plan the wearer follows now, when saving and following this one would set it resting.
    private var resting: TrainingProgram? {
        model.programs.first { $0.isActive && $0.kind == .strength && $0.id != adjusting?.id }
    }

    @ViewBuilder private var board: some View {
        PlanBoardView(state: state, model: model)
        if let draft = state.draft, !draft.routines.isEmpty {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                PlanReviewCard(review: model.review(of: draft.program, routines: draft.routines,
                                                    askedMinutesPerSession: state.minutes),
                               routineTitles: Dictionary(draft.routines.map { ($0.id, $0.title) },
                                                         uniquingKeysWith: { first, _ in first }),
                               experience: state.experience)
                ifThen
                if adjusting != nil {
                    Button { save(follow: adjusting?.isActive ?? false) } label: {
                        Text(PlanBoardText.saveChanges).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .tint(TrainingMuscleMapAppearance.accent).disabled(saving)
                    Text(PlanBoardText.adjustNote).font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                } else {
                    Button { save(follow: true) } label: {
                        Text(PlanBoardText.saveAndStart).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .tint(TrainingMuscleMapAppearance.accent).disabled(saving)
                    if let resting {
                        Label(PlanBoardText.restsNotice(resting.title), systemImage: "moon.zzz")
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button { save(follow: false) } label: {
                        Text(PlanBoardText.saveOnly).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).controlSize(.large).disabled(saving)
                    Text(PlanBoardText.saveNote).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
            }
            .padding(.horizontal, NoopMetrics.space4)
        }
    }

    /// The if-then plan (Q61) on the save screen, where the plan is about to become a week: when it happens.
    private var ifThen: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Label(PlanBoardText.leverTitle(.ifThen), systemImage: PlanBoardText.symbol(.ifThen))
                .font(.system(.headline, design: .rounded)).foregroundStyle(StrandPalette.textPrimary)
            PlanFlowChips(items: PlanIntent.Cue.allCases, title: { PlanIntentText.cue($0) },
                          chosen: { state.cue == $0 }, tint: PlanTint.accent,
                          action: { cue in state.cue = state.cue == cue ? nil : cue })
            if let sentence = PlanIntentText.ifThen(state.intent) {
                Text(sentence).font(StrandFont.subhead.weight(.semibold)).foregroundStyle(PlanTint.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(PlanIntentText.ifThenNote).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NoopMetrics.space4)
        .background(StrandPalette.surfaceRaised.opacity(0.5), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Saving

    private func save(follow: Bool) {
        guard let draft = state.draft, !draft.routines.isEmpty, !saving, let memory = state.memory else { return }
        saving = true
        Task {
            let saved = await model.saveBoardPlan(draft, memory: memory, replacing: state.adjusted,
                                                  activate: follow, repo: repo)
            guard let saved else { saving = false; return }
            let today = Repository.localDayKey(Date())
            // The health answers go to the safety record, the sore spots to the body marks, the eating goal to the
            // eating plan: all only now, so leaving the builder without saving changes nothing.
            let safety = state.safety
            if safety != TrainingSafetyPrefs.load() {
                TrainingSafetyPrefs.change(repo: repo) { $0 = safety }
            }
            let marks = BodyCare.decode(UserDefaults.standard.string(forKey: BodyCare.settingsKey))
            let marked = BodyCare.marking(state.spare, in: marks, today: today)
            if marked != marks { UserDefaults.standard.set(BodyCare.encode(marked), forKey: BodyCare.settingsKey) }
            if let eating = state.eating, cards.contains(.nutrition) {
                let existing = DietPlan.decode(UserDefaults.standard.string(forKey: DietPlan.storageKey))
                if let plan = PlanEatingGoal.apply(eating, to: existing, today: today,
                                                   weightKg: await repo.latestWeightKg(),
                                                   now: Int(Date().timeIntervalSince1970)),
                   let raw = plan.encoded() {
                    UserDefaults.standard.set(raw, forKey: DietPlan.storageKey)
                }
            }
            // The brief has been used; the next plan starts from a new talk.
            if state.brief != nil { UserDefaults.standard.removeObject(forKey: PlanCoachBrief.storageKey) }
            saving = false
            onSaved(saved)
            dismiss()
        }
    }
}

/// The ready-made plans. Picking one writes it as a resting plan, so nothing changes in the week
/// until the wearer takes it up on its page.
struct TrainingTemplateListView: View {
    @ObservedObject var model: TrainingHubModel
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    var onSaved: (TrainingProgram) -> Void = { _ in }
    @State private var saving = false
    /// Each template's own training days, read from the plan it makes rather than guessed from the
    /// number of days: a strip that lit the wrong days would be a picture of a plan nobody gets.
    /// Filled after the list is up, so the list still costs nothing to show.
    @State private var weeks: [String: Set<TrainingWeekday>] = [:]

    private var templates: [TrainingProgramCatalog.Template] {
        TrainingProgramCatalog.templates(exercises: model.exercises)
    }

    var body: some View {
        List {
            Section {
                ForEach(templates) { template in
                    Button { pick(template) } label: { row(template) }.disabled(saving)
                }
            } footer: {
                Text("A plan you pick here rests until you follow it, and everything in it can be edited.")
            }
        }
        .forgeListBackground()
        .task { await loadWeeks() }
        .navigationTitle(Text("Ready-made plans"))
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    /// Off the main actor: making a template's plan runs the whole builder over the exercise library,
    /// and the list is up before any of it starts. The strips fill in when the work is done.
    private func loadWeeks() async {
        guard weeks.isEmpty else { return }
        let now = Int(Date().timeIntervalSince1970)
        let step = TrainingPreferences.weightStep(for: ["barbell"])
        let made = templates
        let built = await Task.detached(priority: .userInitiated) { () -> [String: Set<TrainingWeekday>] in
            Dictionary(made.map { ($0.id, Set($0.make(now, step).program.schedule.keys)) },
                       uniquingKeysWith: { first, _ in first })
        }.value
        weeks = built
    }

    private func row(_ template: TrainingProgramCatalog.Template) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Text(LocalizedStringKey(template.title)).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
            Text(LocalizedStringKey(template.summary)).font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
            if let days = weeks[template.id] {
                TrainingWeekStrip(days: days, height: TrainingWeekStrip.compact)
            }
            // The strip already counts the days; saying it again underneath is a second readout of
            // one fact, so the count is only written out while the strip is still being worked out.
            let countsDays = weeks[template.id] == nil
            let credit = template.origin.name.flatMap { name in
                template.origin.attribution.map { "\(name), \($0)" }
            }
            let missing = missingEquipment(template)
            if countsDays || credit != nil || missing != nil {
                HStack(spacing: 6) {
                    if countsDays { Text("\(template.daysPerWeek) days a week") }
                    if let credit {
                        if countsDays { Text("·") }
                        Text(credit)
                    }
                    if let missing {
                        if countsDays || credit != nil { Text("·") }
                        Text("Needs \(missing)").foregroundStyle(StrandPalette.statusWarningForeground)
                    }
                }
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .padding(.vertical, NoopMetrics.space1)
    }

    /// Equipment the wearer has not said they have. The template is still offered, with the gap
    /// named: the setting may simply be empty, and nobody should be locked out of a plan by it.
    private func missingEquipment(_ template: TrainingProgramCatalog.Template) -> String? {
        let available = TrainingPreferences.availableEquipment
        guard !available.isEmpty, !template.requiredEquipment.isEmpty else { return nil }
        let missing = template.requiredEquipment.subtracting(available.map(TrainingEquipmentCatalog.canonical))
        guard !missing.isEmpty else { return nil }
        return missing.sorted().joined(separator: ", ")
    }

    private func pick(_ template: TrainingProgramCatalog.Template) {
        guard !saving else { return }
        saving = true
        let result = template.make(Int(Date().timeIntervalSince1970),
                                   TrainingPreferences.weightStep(for: ["barbell"]))
        Task {
            let saved = await model.saveBuiltPlan(result.program, routines: result.routines,
                                                  activate: false, repo: repo)
            saving = false
            guard saved else { return }
            onSaved(result.program)
            dismiss()
        }
    }
}
