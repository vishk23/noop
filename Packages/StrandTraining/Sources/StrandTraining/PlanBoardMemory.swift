import Foundation

/// What the board knew when it saved a plan: the answers that are not stored elsewhere and why each exercise is
/// there. Kept in the plan's origin (one stored column, no schema change) so "Adjust" on the plan page opens the board
/// where the wearer left it.
///
/// Not kept here on purpose: the spared parts, which live in `BodyCare` (every planner reads them, one source), the
/// goal and the if-then plan, which live in the plan's `targets.intent`, and the days, which are its schedule.
///
/// Analysis migration required: no. Planning memory, nothing derived.
public struct PlanBoardMemory: Codable, Equatable, Sendable {
    public var minutes: Int?
    public var experience: TrainingExperience?
    public var emphasis: TrainingEmphasis?
    public var weightStepKg: Double?
    public var focus: [TrainingBodyRegion]
    public var pins: [PlanPin]
    /// Why each exercise is there, keyed by the routine entry's id.
    public var reasons: [String: PlanReason]
    /// The ready-made programme the plan came from, when it did.
    public var templateId: String?
    /// What the wearer told the coach to build the plan from (stage "coach builds with"), kept on the device.
    public var coachMessage: String?
    /// The weekdays the wearer moved sessions to on the board, in session order.
    public var weekdays: [TrainingWeekday]?

    public init(minutes: Int? = nil, experience: TrainingExperience? = nil, emphasis: TrainingEmphasis? = nil,
                weightStepKg: Double? = nil, focus: [TrainingBodyRegion] = [], pins: [PlanPin] = [],
                reasons: [String: PlanReason] = [:], templateId: String? = nil, coachMessage: String? = nil,
                weekdays: [TrainingWeekday]? = nil) {
        self.minutes = minutes; self.experience = experience; self.emphasis = emphasis
        self.weightStepKg = weightStepKg; self.focus = focus; self.pins = pins; self.reasons = reasons
        self.templateId = templateId; self.coachMessage = coachMessage; self.weekdays = weekdays
    }

    /// The memory of a board about to save `draft`, built from `request`.
    public static func of(_ request: PlanRequest, draft: PlanDraft, templateId: String? = nil,
                          coachMessage: String? = nil) -> PlanBoardMemory {
        PlanBoardMemory(minutes: request.minutesPerSession, experience: request.experience, emphasis: request.emphasis,
                        weightStepKg: request.weightStepKg, focus: request.focus, pins: request.pins,
                        reasons: Dictionary(uniqueKeysWithValues: draft.reasons.map { ($0.key.uuidString, $0.value) }),
                        templateId: templateId, coachMessage: coachMessage, weekdays: request.weekdays)
    }

    /// The request a saved plan is reopened with: its memory where there is one, the plan itself for the rest.
    /// `spare` comes from `BodyCare`, the caller's.
    public static func request(for program: TrainingProgram, spare: Set<BodyCare.Part>,
                               equipment: Set<String>, fallbackStepKg: Double) -> PlanRequest {
        let memory = program.origin.board
        var request = PlanRequest(daysPerWeek: program.targets.sessionsPerWeek
                                    ?? program.schedule.values.filter { !$0.isEmpty }.count,
                                  equipment: equipment, experience: memory?.experience ?? .beginner,
                                  emphasis: memory?.emphasis ?? .balanced, minutesPerSession: memory?.minutes ?? 60,
                                  weightStepKg: memory?.weightStepKg ?? fallbackStepKg, title: program.title,
                                  block: program.block, intent: program.targets.intent)
        request.focus = memory?.focus ?? []
        request.pins = memory?.pins ?? []
        request.weekdays = memory?.weekdays
        request.spare = spare
        return request
    }

    /// Whether the board can rebuild the plan from its answers, or only swap exercises in its own sessions (a plan
    /// written routine by routine, an import, a ready-made programme).
    public static func rebuilds(_ program: TrainingProgram) -> Bool {
        program.origin.kind == .builder && program.origin.board?.templateId == nil
    }

    /// The plan made the wearer's own, after the board said so: changing the days of a ready-made programme or of a
    /// plan written by hand means building it again from the answers. Its source name and turn order go, since the
    /// sessions are no longer the programme's.
    public static func madeOwn(_ program: TrainingProgram) -> TrainingProgram {
        var own = program
        own.origin = .builder
        return own
    }
}

extension PlanBuilder {

    /// A changed plan saved over the plan it came from: the plan keeps its id, whether it is followed, when it was
    /// made and its block, and its sessions keep their ids in week order, so a day's own change, the planned week and
    /// the history keep pointing at them. Sessions already done stay as they were logged; the change applies from the
    /// next session not yet done.
    public static func replacing(_ existing: TrainingProgram, routines old: [TrainingRoutine],
                                 with draft: PlanDraft, memory: PlanBoardMemory?, now: Int)
        -> (program: TrainingProgram, routines: [TrainingRoutine]) {
        let oldOrder = TrainingProgramEditing.inWeekOrder(old, schedule: existing.schedule).map(\.id)
        let newOrder = TrainingProgramEditing.inWeekOrder(draft.routines, schedule: draft.program.schedule).map(\.id)
        var idFor: [UUID: UUID] = [:]
        for (index, id) in newOrder.enumerated() where index < oldOrder.count { idFor[id] = oldOrder[index] }
        let oldById = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var entryFor: [String: String] = [:]
        let routines = draft.routines.map { routine -> TrainingRoutine in
            let id = idFor[routine.id] ?? routine.id
            let exercises = routine.exercises.map { entry -> RoutineExercise in
                let kept = carried(entry, from: oldById[id]?.exercises ?? [])
                entryFor[entry.id.uuidString] = kept.id.uuidString
                return kept
            }
            return TrainingRoutine(id: id, title: routine.title, notes: routine.notes, exercises: exercises,
                                   defaultProgression: routine.defaultProgression,
                                   excludeFromProgression: routine.excludeFromProgression, programId: existing.id,
                                   createdAt: old.first { $0.id == id }?.createdAt ?? now, updatedAt: now)
        }
        var program = TrainingProgram(id: existing.id, title: existing.title, kind: existing.kind, notes: existing.notes,
                                  targets: draft.program.targets,
                                  block: keptBlock(existing, draft: draft.program.block, now: now),
                                  schedule: draft.program.schedule.mapValues { $0.map { idFor[$0] ?? $0 } },
                                  isActive: existing.isActive, origin: existing.origin,
                                  createdAt: existing.createdAt, updatedAt: now)
        if program.targets.intent == nil { program.targets.intent = existing.targets.intent }
        // What the wearer already answered stays answered: a lighter week they took, the offer they turned down and
        // the test week. Adjusting the plan is not a reason to ask again or to end the lighter week.
        program.targets.lighterWeekFrom = existing.targets.lighterWeekFrom
        program.targets.lighterWeekAnsweredThrough = existing.targets.lighterWeekAnsweredThrough
        program.targets.testWeekAnswered = existing.targets.testWeekAnswered
        var memory = memory
        if let reasons = memory?.reasons {
            memory?.reasons = Dictionary(reasons.map { (entryFor[$0.key] ?? $0.key, $0.value) },
                                         uniquingKeysWith: { a, _ in a })
        }
        program.origin.board = memory
        return (program, routines)
    }

    /// The block after the board changed it. An unchanged length keeps the block as it was, settings and start day
    /// included; a new length keeps the running block's settings and start day; a block switched off goes. A block
    /// newly added to a plan being followed starts today, as activating a plan would start it.
    static func keptBlock(_ existing: TrainingProgram, draft: TrainingProgramBlock?, now: Int) -> TrainingProgramBlock? {
        guard let draft else { return nil }
        guard var block = existing.block else {
            var added = draft
            if existing.isActive, added.startedOn == nil {
                added.startedOn = TrainingBlockState.dayKey(Date(timeIntervalSince1970: TimeInterval(now)))
            }
            return added
        }
        block.weeks = draft.weeks
        return block
    }

    /// An exercise that stays in a session keeps what the sessions already taught it: its entry id and the target
    /// weights progression wrote into its sets, set by set in order. A new exercise starts from its own history.
    static func carried(_ entry: RoutineExercise, from old: [RoutineExercise]) -> RoutineExercise {
        guard let before = old.first(where: { $0.exerciseId == entry.exerciseId }) else { return entry }
        var sets = entry.sets
        for phase in [TrainingSetPhase.warmup, .work] {
            let targets = before.sets.filter { $0.phase == phase }.map(\.targetWeightKg)
            var seen = 0
            for index in sets.indices where sets[index].phase == phase {
                if seen < targets.count, sets[index].targetWeightKg == nil { sets[index].targetWeightKg = targets[seen] }
                seen += 1
            }
        }
        let kept = RoutineExercise(id: before.id, exerciseId: entry.exerciseId, sets: sets,
                                   restSeconds: entry.restSeconds, warmupRestSeconds: entry.warmupRestSeconds,
                                   supersetId: entry.supersetId, progression: entry.progression,
                                   barWeightKg: before.barWeightKg, loadSemantics: before.loadSemantics,
                                   note: before.note)
        return kept
    }
}
