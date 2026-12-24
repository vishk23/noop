import Foundation
import StrandAnalytics
import StrandTraining
import WhoopStore

/// Keeps the walking or running plan's coming days in the one plan (`plannedDay`), on both platforms: the iPhone
/// calls it after the guidance read, Android through the core op `ladder.sync`. The step comes from the entries the
/// wearer marked done (`LadderProgress.currentStep`), so the plan follows what happened, and an entry the wearer
/// already answered (done, skipped, moved) is never written over.
public enum LadderPlanSync {
    /// How far ahead the plan's days are written.
    public static let daysAhead = 13

    public struct Result: Equatable, Sendable, Encodable {
        /// The step the wearer is on now.
        public let step: Int
        public let stepCount: Int
        /// Entries written or replaced, and planned entries removed because the plan no longer has that day.
        public let written: Int
        public let removed: Int
    }

    public static func sync(store: WhoopStore, plan: LadderPlan, today: String, holdProgression: Bool,
                            lightWeek: Bool, now: Int = Int(Date().timeIntervalSince1970)) async -> Result? {
        let source = plan.kind.source
        let until = PlannedWeek.addDays(today, daysAhead)
        guard let history = try? await store.plannedDays(from: plan.startedOn < today ? plan.startedOn : today,
                                                         to: until, source: source) else { return nil }
        let past = history.filter { $0.day <= today }
        let step = LadderProgress.currentStep(plan: plan, done: past, today: today, holdProgression: holdProgression)
        let monthAgo = PlannedWeek.addDays(today, -30)
        let longest = past.filter { $0.status == .done && $0.day >= monthAgo }.compactMap(\.durationMin).max()
        let wanted = LadderProgress.entries(plan: plan, from: today, to: until, step: step,
                                            longestRecentMinutes: longest, lightWeek: lightWeek, now: now)
        let existing = Dictionary(history.filter { $0.day >= today }.map { ($0.id, $0) },
                                  uniquingKeysWith: { first, _ in first })
        // Only open entries the plan placed itself are replaced; the wearer's answers stay.
        let toWrite = wanted.compactMap { entry -> PlannedDay? in
            guard let old = existing[entry.id] else { return entry }
            guard old.status == .planned else { return nil }
            let same = old.title == entry.title && old.detail == entry.detail && old.intent == entry.intent
            return same ? nil : PlannedDay(id: entry.id, day: entry.day, source: entry.source, intent: entry.intent,
                                           family: entry.family, title: entry.title, durationMin: entry.durationMin,
                                           detail: entry.detail, createdAt: old.createdAt, updatedAt: now)
        }
        let wantedIds = Set(wanted.map(\.id))
        let toRemove = history.filter { $0.day >= today && $0.status == .planned && !wantedIds.contains($0.id) }
            .map(\.id)
        if !toWrite.isEmpty { try? await store.upsertPlannedDays(toWrite) }
        if !toRemove.isEmpty { try? await store.deletePlannedDays(ids: toRemove) }
        return Result(step: step, stepCount: plan.ladder.count, written: toWrite.count, removed: toRemove.count)
    }

    /// Syncs every plan the wearer runs, from the settings each is stored under (`LadderPlan.Kind.settingsKey`), as
    /// the guidance read left the day: a step held while the safety layer holds progression, one step down in the
    /// light week after a break. `stored` reads one setting (UserDefaults on the iPhone, the arguments Android
    /// passed).
    @discardableResult
    public static func syncAll(store: WhoopStore, today: String, holdProgression: Bool, lightWeek: Bool,
                               noCelebrations: Bool = false, defaults: UserDefaults = .standard,
                               stored: (String) -> String?) async -> [LadderPlan.Kind: Result] {
        var out: [LadderPlan.Kind: Result] = [:]
        for kind in LadderPlan.Kind.allCases {
            guard let plan = LadderPlan.decode(stored(kind.settingsKey)), plan.kind == kind else { continue }
            // A spared knee, hip or ankle holds the step too (Q73).
            let spared = BodyCare.holdsSteps(BodyCare.active(BodyCare.decode(stored(BodyCare.settingsKey)), today: today))
            guard let result = await sync(store: store, plan: plan, today: today,
                                          holdProgression: holdProgression || spared,
                                          lightWeek: lightWeek) else { continue }
            out[kind] = result
            // A step the wearer climbed is a moment (§9.7), celebrated once; the start step is not one.
            if result.step > plan.startStep,
               let moment = TrainingMoments.stepMoment(kind: kind.rawValue, step: result.step, of: result.stepCount,
                                                       today: today) {
                TrainingMoments.record([moment], suppressed: noCelebrations, defaults: defaults)
            }
        }
        return out
    }

    /// How the wearer answered a plan day.
    public enum Answer: String, Sendable {
        case done, painful, skipped, undo
    }

    /// Stores the wearer's answer for one walking or running plan day: done (painful or not), skipped, or undone
    /// back to planned. A painful session does not count toward the next step (`LadderProgress.painEvidence`).
    /// False when the entry is not a plan day or could not be stored.
    @discardableResult
    public static func answer(store: WhoopStore, id: String, _ answer: Answer, reason: String? = nil,
                              now: Int = Int(Date().timeIntervalSince1970)) async -> Bool {
        guard let found = try? await store.plannedDay(id: id),
              found.source == .walkPlan || found.source == .runPlan else { return false }
        var entry = found
        switch answer {
        case .done:
            entry.status = .done; entry.completionEvidence = "wearer"; entry.skipReason = nil
        case .painful:
            entry.status = .done; entry.completionEvidence = LadderProgress.painEvidence; entry.skipReason = nil
        case .skipped:
            entry.status = .skipped; entry.completionEvidence = nil; entry.skipReason = reason
        case .undo:
            entry.status = .planned; entry.completionEvidence = nil; entry.skipReason = nil
        }
        entry.updatedAt = now
        return (try? await store.upsertPlannedDays([entry])) != nil
    }

    /// Removes the plan's open days from today on, when the wearer ends the plan. Done and skipped days stay.
    public static func end(store: WhoopStore, kind: LadderPlan.Kind, today: String) async {
        guard let open = try? await store.plannedDays(from: today, to: "9999-12-31", source: kind.source) else { return }
        let ids = open.filter { $0.status == .planned || $0.status == .moved }.map(\.id)
        if !ids.isEmpty { try? await store.deletePlannedDays(ids: ids) }
    }
}
