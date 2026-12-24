import Foundation

// MARK: - Training Studio: swapping an exercise (round-2 plan D.8)
//
// The board's "Swap": the same movement first, in the order of the wearer's style, never an exercise they do not
// want, lack the equipment for, spare a part from, already have in the session or hold back after a joint report
// (`ExerciseSwap.held`, 14 days). A swap applies to one week, or to the whole plan, where it is also kept as a pin so a
// rebuild keeps it.
//
// Analysis migration required: no. The plan is input.

public enum StudioSwap {
    public enum Scope: String, Codable, CaseIterable, Sendable { case thisWeek, wholePlan }

    /// Up to `limit` exercises to swap `exerciseId` for in `session`, best first.
    public static func options(for exerciseId: String, session: StudioSession, setup: StudioSetup,
                               catalogue: [TrainingExercise], held: Set<String> = [],
                               limit: Int = 6) -> [TrainingExercise] {
        let cat = StudioCatalogue(catalogue)
        guard let current = cat.resolve(exerciseId) ?? catalogue.first(where: { $0.id == exerciseId }) else { return [] }
        let inSession: Set<String> = {
            guard case .strength(let st) = session.content else { return [] }
            return Set(st.exercises.map { cat.key($0.exerciseId) })
        }()
        let marks = setup.spare.sorted { $0.rawValue < $1.rawValue }.map { BodyCare.Mark(part: $0, until: nil) }
        let pattern = TrainingMuscleProjection.anatomy(for: current)?.movementPattern
        let suggested = ExerciseSwap.suggestions(for: current, library: catalogue, equipment: setup.usableEquipment,
                                                 held: held, limit: 40)
            .filter { e in
                let key = cat.key(e.id)
                return !setup.avoided.contains(key) && !setup.avoided.contains(e.id) && !inSession.contains(key)
                    && !held.contains(key) && (marks.isEmpty || !cat.loads(e.id, marks))
            }
        // Same movement first, then the style's implement order; otherwise the suggestion order stands.
        let slot = PlanBuilder.Slot(pattern: pattern ?? .other, isCompound: true)
        let ranked = suggested.enumerated().sorted { a, b in
            let sa = TrainingMuscleProjection.anatomy(for: a.element)?.movementPattern == pattern ? 0 : 1
            let sb = TrainingMuscleProjection.anatomy(for: b.element)?.movementPattern == pattern ? 0 : 1
            if sa != sb { return sa < sb }
            if let style = setup.strength?.style {
                let ra = PlanBuilder.styleRank(a.element.equipmentIds.map(TrainingEquipmentCatalog.canonical), slot: slot, style: style)
                let rb = PlanBuilder.styleRank(b.element.equipmentIds.map(TrainingEquipmentCatalog.canonical), slot: slot, style: style)
                if ra != rb { return ra < rb }
            }
            return a.offset < b.offset
        }
        return Array(ranked.map(\.element).prefix(limit))
    }
}

extension StudioPlan {
    /// The plan with one exercise swapped. `.thisWeek` changes week `week`'s session (an override); `.wholePlan`
    /// changes the same slot in every phase template and override and keeps the choice as a pin, so a new solve keeps
    /// it. With `neverAgain`, the old exercise joins the ones the wearer does not want.
    public func swapping(entryId: String, sessionId: String, week: Int, to exerciseId: String, scope: StudioSwap.Scope,
                         neverAgain: Bool = false, catalogue: [TrainingExercise] = [], now: Int) -> StudioPlan {
        guard let session = self.week(week).first(where: { $0.id == sessionId }),
              case .strength(let st) = session.content,
              let entry = st.exercises.first(where: { $0.id == entryId }) else { return self }
        func swapped(_ ex: StudioExercise) -> StudioExercise {
            var out = ex
            out.exerciseId = exerciseId
            out.variant = nil
            out.why = [.chosen]
            return out
        }
        var out: StudioPlan
        switch scope {
        case .thisWeek:
            var s = session
            s.content = .strength(StudioStrength(exercises: st.exercises.map { $0.id == entryId ? swapped($0) : $0 }))
            out = replacing(s, inWeek: week, now: now)
        case .wholePlan:
            // The same slot everywhere; a plan from before slots were kept matches the exercise in sessions of the
            // same title.
            func matches(_ ex: StudioExercise, in s: StudioSession) -> Bool {
                if let slot = entry.slot { return ex.slot == slot }
                return ex.exerciseId == entry.exerciseId && s.title == session.title
            }
            func rewrite(_ sessions: [StudioSession]) -> [StudioSession] {
                sessions.map { s in
                    guard case .strength(let x) = s.content else { return s }
                    var s = s
                    s.content = .strength(StudioStrength(exercises: x.exercises.map { matches($0, in: s) ? swapped($0) : $0 }))
                    return s
                }
            }
            out = self
            out.phases = phases.map { var p = $0; p.template = rewrite(p.template); return p }
            out.overrides = overrides.mapValues(rewrite)
            if let slot = entry.slot {
                var prefs = setup.strength ?? StudioStrengthPrefs()
                prefs.pins = PlanPin.setting(PlanPin(pattern: slot.pattern, occurrence: slot.occurrence,
                                                     exerciseId: exerciseId), in: prefs.pins ?? [])
                out.setup.strength = prefs
            }
            out.updatedAt = now
        }
        if neverAgain {
            let key = catalogue.first { $0.id == entry.exerciseId }.map { ExerciseIdentity.key($0) } ?? entry.exerciseId
            out.setup.avoided.insert(key)
        }
        return out
    }
}
