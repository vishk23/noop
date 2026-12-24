import SwiftUI
import StrandDesign
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore

/// What the followed plan asks the wearer after it has run a while (strength planner, round 3): a lighter week when
/// the main lifts slipped (`LighterWeekOffer`), new weights after the first week showed the planned ones were off
/// (`TestWeekCheck`), and whether a spot the planner spared still hurts (`BodyCare.toAsk`). Read the same way the
/// Android doors read them (`CorePlans.lighterWeek`, `plans.testWeek`); shown on the plan page and in the Updates
/// inbox, one answer closes it in both places.
///
/// Analysis migration required: no. Read on demand; an answer writes the plan or the body marks, nothing derived.
struct PlanChecks: Equatable {
    struct Lighter: Equatable {
        let program: TrainingProgram
        let names: [String]
        let throughDay: String
    }

    struct Test: Equatable {
        let program: TrainingProgram
        let routines: [TrainingRoutine]
        let suggestions: [TestWeekCheck.Suggestion]
        let names: [String: String]
    }

    var lighter: Lighter?
    var test: Test?
    var askParts: [BodyCare.Part] = []

    var isEmpty: Bool { lighter == nil && test == nil && askParts.isEmpty }

    /// Reads the followed strength plan's checks. `planId` narrows them to one plan (its own page).
    static func load(repo: Repository, planId: UUID? = nil) async -> PlanChecks {
        var checks = PlanChecks()
        let today = Repository.localDayKey(Date())
        checks.askParts = BodyCare.toAsk(BodyCare.decode(UserDefaults.standard.string(forKey: BodyCare.settingsKey)),
                                         today: today)
        let programs = await repo.nativeTrainingPrograms()
        guard let program = programs.first(where: { $0.isActive && $0.kind == .strength }),
              planId == nil || planId == program.id else { return checks }
        let routines = await repo.nativeTrainingRoutines(programId: program.id)
        let library = await repo.nativeTrainingExercises()
        let names = Dictionary(library.map { ($0.id, ExerciseNameText.title($0)) }, uniquingKeysWith: { a, _ in a })
        if LighterWeekOffer.applies(to: program, today: today) {
            let history = await repo.resolvedStrengthHistory(days: 120)
            if let offer = LighterWeekReading.offer(
                program: program, routines: routines, library: library, workouts: history.workouts,
                templates: history.templates,
                dietPlanJSON: UserDefaults.standard.string(forKey: DietPlan.storageKey), today: today,
                tzOffsetSeconds: TimeZone.current.secondsFromGMT()) {
                checks.lighter = Lighter(program: program, names: offer.lifts.map { names[$0] ?? $0 },
                                         throughDay: offer.throughDay)
            }
        }
        let workouts = await repo.nativeWorkouts(days: 120).filter { $0.startedAt >= program.createdAt - 86_400 }
        let found = TestWeekCheck.suggestions(program: program, routines: routines, workouts: workouts, today: today,
                                              weightStepKg: TrainingPreferences.weightStep(for: ["barbell"]))
        if !found.isEmpty {
            checks.test = Test(program: program, routines: routines, suggestions: found, names: names)
        }
        return checks
    }

    static func answerLighter(_ lighter: Lighter, take: Bool, repo: Repository) async {
        var changed = LighterWeekReading.answered(lighter.program, throughDay: lighter.throughDay, take: take,
                                                  today: Repository.localDayKey(Date()))
        changed.updatedAt = Int(Date().timeIntervalSince1970)
        try? await repo.storeHandle()?.upsertTrainingProgram(changed)
        await repo.refreshTrainingGuidance()
    }

    static func answerTest(_ test: Test, take: Set<UUID>, repo: Repository) async {
        let now = Int(Date().timeIntervalSince1970)
        let routines = TestWeekCheck.taking(test.suggestions.filter { take.contains($0.entryId) },
                                            in: test.routines, now: now)
        var program = test.program
        program.targets.testWeekAnswered = true
        program.updatedAt = now
        try? await repo.storeHandle()?.replaceTrainingPlan(program, routines: routines)
        await repo.refreshTrainingGuidance()
    }

    static func answer(_ part: BodyCare.Part, stillHurts: Bool) {
        let marks = BodyCare.decode(UserDefaults.standard.string(forKey: BodyCare.settingsKey))
        let answered = BodyCare.answer(marks, part: part, stillHurts: stillHurts,
                                       today: Repository.localDayKey(Date()))
        UserDefaults.standard.set(BodyCare.encode(answered), forKey: BodyCare.settingsKey)
    }
}

/// The checks as cards, each answered in place. `onAnswered` lets the host read its plan again.
struct PlanChecksView: View {
    let checks: PlanChecks
    var onAnswered: () async -> Void = {}
    @EnvironmentObject private var repo: Repository
    @State private var taken: Set<UUID>?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            if let lighter = checks.lighter { lighterCard(lighter) }
            if let test = checks.test { testCard(test) }
            ForEach(checks.askParts, id: \.self) { part in hurtCard(part) }
        }
        .disabled(busy)
    }

    private func card<Content: View>(symbol: String, tint: Color, title: String,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Label(title, systemImage: symbol)
                    .font(StrandFont.subhead.weight(.semibold)).foregroundStyle(tint)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func lighterCard(_ lighter: PlanChecks.Lighter) -> some View {
        card(symbol: "arrow.down.right.circle.fill", tint: StrandPalette.metricCyan, title: PlanBoardText.lighterTitle) {
            Text(PlanBoardText.lighterBody(ListFormatter.localizedString(byJoining: lighter.names)))
                .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NoopMetrics.space2) {
                Button(PlanBoardText.lighterTake) { run { await PlanChecks.answerLighter(lighter, take: true, repo: repo) } }
                    .buttonStyle(.borderedProminent).tint(StrandPalette.metricCyan)
                Button(PlanBoardText.notNow) { run { await PlanChecks.answerLighter(lighter, take: false, repo: repo) } }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func testCard(_ test: PlanChecks.Test) -> some View {
        let chosen = taken ?? Set(test.suggestions.map(\.entryId))
        return card(symbol: "scalemass.fill", tint: StrandPalette.metricAmber, title: PlanBoardText.testTitle) {
            Text(PlanBoardText.testBody).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(test.suggestions, id: \.entryId) { s in
                Toggle(isOn: Binding(
                    get: { chosen.contains(s.entryId) },
                    set: { on in
                        var next = chosen
                        if on { next.insert(s.entryId) } else { next.remove(s.entryId) }
                        taken = next
                    })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(test.names[s.exerciseId] ?? s.exerciseId).font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(PlanBoardText.testChange(TrainingPreferences.formattedWeight(s.loggedKg),
                                                      TrainingPreferences.formattedWeight(s.suggestedKg)))
                            .font(StrandFont.caption.monospacedDigit())
                            .foregroundStyle(s.isHeavier ? StrandPalette.statusPositive : StrandPalette.textSecondary)
                    }
                }
                .tint(StrandPalette.metricAmber)
            }
            HStack(spacing: NoopMetrics.space2) {
                Button(PlanBoardText.testTake) { run { await PlanChecks.answerTest(test, take: chosen, repo: repo) } }
                    .buttonStyle(.borderedProminent).tint(StrandPalette.metricAmber).disabled(chosen.isEmpty)
                Button(PlanBoardText.testKeep) { run { await PlanChecks.answerTest(test, take: [], repo: repo) } }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func hurtCard(_ part: BodyCare.Part) -> some View {
        card(symbol: "bandage.fill", tint: PlanTint.hurt, title: PlanBoardText.stillHurtsTitle(PlanBoardText.part(part))) {
            Text(PlanBoardText.stillHurtsBody).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NoopMetrics.space2) {
                Button(PlanBoardText.stillHurtsYes) { run { PlanChecks.answer(part, stillHurts: true) } }
                    .buttonStyle(.bordered)
                Button(PlanBoardText.stillHurtsNo) { run { PlanChecks.answer(part, stillHurts: false) } }
                    .buttonStyle(.borderedProminent).tint(StrandPalette.statusPositive)
            }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task {
            await work()
            taken = nil
            await onAnswered()
            busy = false
        }
    }
}
