import Foundation

// MARK: - Training Studio: from the plan to the dated days
//
// The plan is one document; the rest of the app reads dated `plannedDay` rows (`PlannedWeek`) and runs strength
// sessions as `TrainingRoutine`s in the logger. This turns the plan's coming weeks into both, with identities derived
// from the plan, so building the same weeks again updates rows and routines instead of adding new ones.
//
// The rule for a changed plan (decided): it applies from the next session that is not done. A row the wearer has
// answered (done, skipped, declined) or moved stays as it is, and so does an open row in the past; open rows from
// today on follow the plan, and those the plan no longer holds are removed.
//
// Analysis migration required: no. Plans are input.

public enum StudioMaterialize {

    // MARK: Identities

    /// The row id of one dated session: "studio:<planId>:<weekIndex>:<sessionId>".
    public static func rowId(planId: String, week: Int, sessionId: String) -> String {
        "studio:\(planId):\(week):\(sessionId)"
    }

    /// Whether a row belongs to the plan.
    public static func belongs(_ row: PlannedDay, to planId: String) -> Bool {
        row.source == .studio && row.id.hasPrefix("studio:\(planId):")
    }

    /// The week index a row of the plan was materialised for.
    public static func week(ofRow row: PlannedDay, planId: String) -> Int? {
        guard belongs(row, to: planId) else { return nil }
        return Int(row.id.dropFirst("studio:\(planId):".count).prefix { $0 != ":" })
    }

    /// The `TrainingProgram` that owns the plan's routines (every routine belongs to a program). The sync keeps it
    /// resting, so `TrainingPlan` and the weekday schedule never place these routines; the plan's rows do.
    public static func programId(planId: String) -> UUID {
        TrainingCSVImporter.deterministicUUID("studio-program:\(planId)")
    }

    /// The routine of one week's strength session. The week is part of the identity because the growth rule and the
    /// lighter week change a session's sets from week to week, and several weeks are materialised at once.
    public static func routineId(planId: String, week: Int, sessionId: String) -> UUID {
        TrainingCSVImporter.deterministicUUID("studio-routine:\(planId):\(week):\(sessionId)")
    }

    /// The plan's week and session a logged routine came from (round-2 plan B.4.1, S51): the logger's path into the
    /// Studio's completion screen. Nil for a routine of no strength session of this plan.
    public static func session(ofRoutine routine: UUID, in plan: StudioPlan) -> (week: Int, session: StudioSession)? {
        for week in 0..<plan.totalWeeks {
            for s in plan.week(week) where s.family == .strength
                && routineId(planId: plan.id, week: week, sessionId: s.id) == routine {
                return (week, s)
            }
        }
        return nil
    }

    /// The routine a session of week `week` is logged with, found among `routines` by its own id. Nil when it is not
    /// there, never another session's routine: two strength sessions on one day each start their own.
    public static func routine(of session: StudioSession, planId: String, week: Int,
                               among routines: [TrainingRoutine]) -> TrainingRoutine? {
        let id = routineId(planId: planId, week: week, sessionId: session.id)
        return routines.first { $0.id == id }
    }

    // MARK: Routine

    /// The routine the logger runs for a strength session, nil for any other content.
    public static func routine(for session: StudioSession, planId: String, week: Int, now: Int) -> TrainingRoutine? {
        guard case .strength(let strength) = session.content else { return nil }
        let id = routineId(planId: planId, week: week, sessionId: session.id)
        let exercises = strength.exercises.enumerated().map { index, ex -> RoutineExercise in
            let exerciseId = TrainingCSVImporter.deterministicUUID("studio-exercise:\(id.uuidString):\(index):\(ex.id)")
            let sets = ex.sets.enumerated().map { setIndex, set in
                RoutineSetPlan(id: TrainingCSVImporter.deterministicUUID("studio-set:\(exerciseId.uuidString):\(setIndex)"),
                               phase: set.kind == .warmup ? .warmup : .work,
                               intensifier: set.kind == .amrap ? .amrap : .none,
                               targetWeightKg: set.weightKg, repsMin: set.repsMin, repsMax: set.repsMax,
                               targetDurationS: set.durationS, tempo: set.tempo, targetRIR: set.rir)
            }
            let superset = ex.supersetGroup.map {
                TrainingCSVImporter.deterministicUUID("studio-superset:\(id.uuidString):\($0)")
            }
            return RoutineExercise(id: exerciseId, exerciseId: ex.exerciseId, sets: sets, restSeconds: ex.restSeconds,
                                   supersetId: superset,
                                   progression: progression(ex, policy: strength.progression ?? .doubleProgression),
                                   note: ex.note)
        }
        return TrainingRoutine(id: id, title: session.title, exercises: exercises,
                               defaultProgression: ProgressionConfiguration(
                                   policy: strength.progression ?? .doubleProgression, equipmentStep: true),
                               excludeFromProgression: strength.progression == .off,
                               programId: programId(planId: planId), createdAt: now, updatedAt: now)
    }

    /// The logger's progression for one exercise: the session's rule over the exercise's own repetition range (its first
    /// working set), stepped by the equipment's own step (`ProgressionConfiguration.equipmentStep`).
    static func progression(_ ex: StudioExercise, policy: ProgressionPolicy) -> ProgressionConfiguration {
        let work = ex.sets.first { $0.kind != .warmup }
        let low = work?.repsMin ?? work?.repsMax ?? 8
        return ProgressionConfiguration(policy: policy, repsMin: low, repsMax: max(low, work?.repsMax ?? low),
                                        equipmentStep: true)
    }

    /// The routines of rows of the plan that carry one, read back from each row's session (`detail`).
    public static func routines(for rows: [PlannedDay], planId: String, now: Int) -> [TrainingRoutine] {
        rows.compactMap { row in
            guard row.routineId != nil, let week = week(ofRow: row, planId: planId),
                  let session = session(of: row) else { return nil }
            return routine(for: session, planId: planId, week: week, now: now)
        }
    }

    /// The session a Studio row carries.
    public static func session(of row: PlannedDay) -> StudioSession? {
        guard row.source == .studio, let data = row.detail?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(StudioSession.self, from: data)
    }

    // MARK: Rows

    /// The rows weeks `fromWeek ..< fromWeek + weeks` of the plan should have, against what is stored.
    ///
    /// - Parameters:
    ///   - existing: stored `.studio` rows; rows of other plans are ignored.
    ///   - today: the local day ("yyyy-MM-dd"). Nothing before it is written or removed.
    /// - Returns: rows to write (new or changed, a changed row keeps its `createdAt`) and ids of open rows from today
    ///   on that the plan no longer holds.
    public static func plannedDays(plan: StudioPlan, fromWeek: Int, weeks: Int, existing: [PlannedDay], today: String,
                                   now: Int) -> (upsert: [PlannedDay], deleteIds: [String]) {
        let first = max(0, fromWeek)
        let end = min(plan.totalWeeks, first + max(0, weeks))
        let mine = existing.filter { belongs($0, to: plan.id) }
        let stored = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var wanted = Set<String>()
        var upsert: [PlannedDay] = []
        for week in first..<max(first, end) {
            for (day, session) in plan.datedWeek(week) {
                guard let row = row(for: session, day: day, planId: plan.id, week: week, now: now) else { continue }
                wanted.insert(row.id)
                guard day >= today else { continue }
                guard let old = stored[row.id] else { upsert.append(row); continue }
                // The wearer's answers, moved rows and past rows stay as they are.
                guard old.status == .planned, old.day >= today else { continue }
                var replaced = row
                replaced.createdAt = old.createdAt
                replaced.updatedAt = old.updatedAt
                if replaced != old {
                    replaced.updatedAt = now
                    upsert.append(replaced)
                }
            }
        }
        // Open rows from today on that the plan no longer holds. Rows of later weeks the window has not reached stay
        // until it does, unless the plan has ended before them.
        let deleteIds = mine.filter { row in
            guard row.status == .planned, row.day >= today, !wanted.contains(row.id) else { return false }
            guard let week = week(ofRow: row, planId: plan.id) else { return true }
            return week < end || week >= plan.totalWeeks
        }.map(\.id).sorted()
        return (upsert, deleteIds)
    }

    /// The row of one dated session, nil for rest.
    static func row(for session: StudioSession, day: String, planId: String, week: Int, now: Int) -> PlannedDay? {
        if case .rest = session.content { return nil }
        let isStrength: Bool
        let zone: Int?
        switch session.content {
        case .strength: isStrength = true; zone = nil
        case .endurance, .fixed: isStrength = false; zone = session.effort.zone
        default: isStrength = false; zone = nil
        }
        return PlannedDay(id: rowId(planId: planId, week: week, sessionId: session.id), day: day, source: .studio,
                          intent: session.intent, family: session.family, title: session.title,
                          routineId: isStrength ? routineId(planId: planId, week: week, sessionId: session.id) : nil,
                          durationMin: session.minutes > 0 ? session.minutes : nil, zone: zone,
                          detail: encode(session), createdAt: now, updatedAt: now)
    }

    static func encode(_ session: StudioSession) -> String? {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(session)).flatMap { String(data: $0, encoding: .utf8) }
    }
}
