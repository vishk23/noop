import Foundation

// MARK: - Training Studio: an AgeLess lever "Into my plan" (round-2 plan C.P2.3)
//
// One lever of AgeLess (strength, easy minutes, hard minutes) written into the followed plan from a week on, as the
// wearer's confirmed change. The plan's own sessions are reused: a strength session copies the plan's first lifts,
// easy minutes lengthen easy sessions, hard minutes turn part of one easy session into intervals. The validator then
// repairs the result as for any plan. Nil when no day has room.
//
// Analysis migration required: no. A plan is the wearer's input.

public enum StudioAddDose {
    public enum Component: String, Codable, CaseIterable, Sendable {
        case strength, zone13, zone45

        /// The step one tap adds, in minutes a week (the AgeLess lever's own step).
        public var minutes: Int {
            switch self {
            case .strength: return 20
            case .zone13: return 30
            case .zone45: return 10
            }
        }
    }

    /// Working sets per exercise of the added strength session: a short full-body session of about 20 minutes.
    static let strengthSets = 2
    static let strengthExercises = 3
    /// The shortest easy session that can hold the added intervals with an easy start and end.
    static let intervalHostMinutes = 30
    /// The intervals: hard repeats of two minutes with two easy, adding `zone45.minutes` hard minutes.
    static let intervalWorkSeconds = 120
    static let intervalRecoverSeconds = 120

    /// The plan with the lever added from week `fromWeek` on (every later week of the current phase as an override,
    /// every later phase in its template), or nil when nothing fits.
    public static func add(_ component: Component, to plan: StudioPlan, fromWeek: Int,
                           catalog: [TrainingExercise]) -> StudioPlan? {
        guard fromWeek >= 0, fromWeek < plan.totalWeeks else { return nil }
        var p = plan
        var changed = false
        var start = 0
        for (index, phase) in plan.phases.enumerated() {
            defer { start += phase.weeks }
            let end = start + phase.weeks
            guard end > fromWeek, ![.taper, .race, .recovery].contains(phase.kind) else { continue }
            if start >= fromWeek {
                if let t = week(component, plan.phases[index].template, plan: plan, catalog: catalog) {
                    p.phases[index].template = t
                    changed = true
                }
                for w in start..<end where p.overrides[w] != nil {
                    if let o = week(component, p.overrides[w]!, plan: plan, catalog: catalog) {
                        p.overrides[w] = o; changed = true
                    }
                }
            } else {
                for w in fromWeek..<end where !plan.isLighterWeek(w) {
                    if let o = week(component, plan.week(w), plan: plan, catalog: catalog) {
                        p.overrides[w] = o; changed = true
                    }
                }
            }
        }
        return changed ? p : nil
    }

    /// One week with the lever added, or nil when it does not fit.
    static func week(_ component: Component, _ week: [StudioSession], plan: StudioPlan,
                     catalog: [TrainingExercise]) -> [StudioSession]? {
        switch component {
        case .strength: return addStrength(week, plan: plan, catalog: catalog)
        case .zone13: return lengthenEasy(week, plan: plan)
        case .zone45: return addIntervals(week)
        }
    }

    private static func used(_ week: [StudioSession], _ day: TrainingWeekday) -> Int {
        week.filter { $0.weekday == day && !PlanScheduler.isRest($0) }.reduce(0) { $0 + $1.minutes }
    }

    // MARK: Strength

    private static func addStrength(_ week: [StudioSession], plan: StudioPlan,
                                    catalog: [TrainingExercise]) -> [StudioSession]? {
        let minutes = Component.strength.minutes
        // A free day with room, not next to a strength day (48 h for the same muscles, science.md topic 6).
        let strengthDays = Set(week.filter { $0.family == .strength }.map(\.weekday.rawValue))
        let day = plan.availability.days.filter { $0.minutes > 0 }.map(\.weekday).first { d in
            week.allSatisfy { $0.weekday != d || PlanScheduler.isRest($0) }
                && plan.availability.day(d).map { $0.minutes - used(week, d) >= minutes } == true
                && !strengthDays.contains { abs($0 - d.rawValue) <= 1 || abs($0 - d.rawValue) == 6 }
        }
        guard let day, let exercises = exercises(week, plan: plan, catalog: catalog), !exercises.isEmpty else { return nil }
        // One id per day, so a second tap that finds another free day never repeats an id in the week.
        let session = StudioSession(id: "agelessStrength-\(day.rawValue)", family: .strength, effort: .steady, title: "Full body",
                                    weekday: day, minutes: minutes, serves: [],
                                    content: .strength(StudioStrength(exercises: exercises)),
                                    reasons: [.wantedByWearer])
        return (week + [session]).sorted { ($0.weekday.rawValue, $0.id) < ($1.weekday.rawValue, $1.id) }
    }

    /// The plan's own first lifts at two sets, or a body-weight-friendly full body from the catalogue.
    private static func exercises(_ week: [StudioSession], plan: StudioPlan,
                                  catalog: [TrainingExercise]) -> [StudioExercise]? {
        let sets = (0..<strengthSets).map { _ in StudioSet(kind: .working, repsMin: 8, repsMax: 12, rir: 2) }
        if let own = week.first(where: { $0.family == .strength }), case .strength(let st) = own.content,
           !st.exercises.isEmpty {
            return st.exercises.prefix(strengthExercises).map {
                StudioExercise(id: "ageless-\($0.exerciseId)", exerciseId: $0.exerciseId, sets: sets, restSeconds: 90)
            }
        }
        let library = catalog.compactMap { ex in TrainingMuscleProjection.anatomy(for: ex).map { (ex, $0) } }
        var used = Set<String>()
        var out: [StudioExercise] = []
        for pattern in [TrainingMovementPattern.squat, .horizontalPush, .horizontalPull] {
            guard let ex = PlanBuilder.candidates(for: pattern, slot: .main(pattern), from: library,
                                                  equipment: plan.setup.usableEquipment, used: used)
                .first(where: { !plan.setup.avoided.contains($0.id) }) else { continue }
            used.insert(ExerciseIdentity.key(ex, anatomy: TrainingMuscleProjection.anatomy(for: ex)))
            out.append(StudioExercise(id: "ageless-\(ex.id)", exerciseId: ex.id, sets: sets, restSeconds: 90))
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Easy minutes

    private static func lengthenEasy(_ week: [StudioSession], plan: StudioPlan) -> [StudioSession]? {
        var left = Double(Component.zone13.minutes)
        var out = week
        let easy = out.indices.filter { i in
            PlanAdaptation.isEasy(out[i]) && out[i].family != .strength && out[i].family != .mobility
                && { if case .endurance = out[i].content { return true }; return false }()
        }
        guard !easy.isEmpty else { return nil }
        let share = left / Double(easy.count)
        for i in easy where left >= 1 {
            let s = out[i]
            guard case .endurance(let e) = s.content else { continue }
            let room = Double((plan.availability.day(s.weekday)?.minutes ?? 0) - used(out, s.weekday))
            let add = min(share.rounded(.up), left, room)
            guard add >= 1, let grown = PlanFeedback.grow(s, e, from: Double(s.minutes), to: Double(s.minutes) + add)
            else { continue }
            out[i] = grown
            left -= add
        }
        return left < Double(Component.zone13.minutes) ? out : nil
    }

    // MARK: Hard minutes

    private static func addIntervals(_ week: [StudioSession]) -> [StudioSession]? {
        // One easy session long enough, the longest first, never the long run.
        guard let i = week.indices.filter({ i in
            let s = week[i]
            guard PlanAdaptation.isEasy(s), s.minutes >= intervalHostMinutes, !s.reasons.contains(.keyLongSession),
                  case .endurance = s.content else { return false }
            return true
        }).max(by: { week[$0].minutes < week[$1].minutes }) else { return nil }
        let s = week[i]
        let repeats = Component.zone45.minutes * 60 / intervalWorkSeconds
        let block = repeats * (intervalWorkSeconds + intervalRecoverSeconds)
        let rest = max(0, s.minutes * 60 - block)
        let steps = [
            StudioStep(id: "\(s.id)-ageless-warm", role: .warmup, length: .seconds(rest / 2), target: .effort(.easy)),
            StudioStep(id: "\(s.id)-ageless-reps", role: .work, length: .seconds(0), children: [
                StudioStep(id: "\(s.id)-ageless-on", role: .work, length: .seconds(intervalWorkSeconds), target: .effort(.hard)),
                StudioStep(id: "\(s.id)-ageless-off", role: .recover, length: .seconds(intervalRecoverSeconds),
                           target: .effort(.recovery)),
            ], repeats: repeats),
            StudioStep(id: "\(s.id)-ageless-cool", role: .cooldown, length: .seconds(rest - rest / 2), target: .effort(.easy)),
        ]
        var n = s
        n.effort = .hard
        n.title = StudioSessionTitle.intervals.english(s.family)
        n.content = .endurance(StudioEndurance(steps: steps))
        n.reasons.append(.wantedByWearer)
        var out = week
        out[i] = n
        return out
    }
}
