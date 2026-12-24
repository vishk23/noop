import Foundation

// MARK: - Training Studio: balance levels with a step-up (round-2 plan E slice 6)
//
// Balance work for older wearers follows the Otago home programme's idea of progression (Campbell 1997, Robertson
// 2002): the same moves, first holding on, then with less support, then held longer, then with the eyes busy
// elsewhere. Every four weeks the plan offers the next level; the wearer decides, and "not yet" waits four more weeks.
// Nothing here promises fewer falls (§9.2 rule 7); the allowed wording is the WHO recommendation.
//
// Analysis migration required: no. Plans are input.

public enum StudioBalanceLevel {
    public static let levels = 1...4
    /// Weeks between two offers to step up (NOOP, after Otago's review visits).
    public static let stepUpWeeks = 4

    /// The standing and walking balance moves; the strength moves (knee bends, sit to stand, heel and toe raises)
    /// keep their dose at every level.
    static let balanceMoves: Set<String> = ["tandem-stand", "one-leg-stand", "sideways-walk", "backward-walk",
                                            "heel-walk", "toe-walk", "tandem-walk", "walk-and-turn"]
    /// The moves held in place, which from level 3 last 90 seconds.
    static let holds: Set<String> = ["tandem-stand", "one-leg-stand"]

    public static func clamped(_ level: Int?) -> Int { min(max(level ?? 1, levels.lowerBound), levels.upperBound) }

    /// Seconds a move lasts at a level.
    static func seconds(_ key: String, level: Int) -> Int {
        level >= 3 && holds.contains(key) ? 90 : 60
    }

    /// The cue a balance move carries: "one-hand" from level 2 (a light touch on the counter), "eyes" at level 4
    /// (turning the head, looking over a shoulder). Level 1 has the block's own cue to stand by a counter.
    static func cue(_ key: String, level: Int) -> String? {
        guard balanceMoves.contains(key) else { return nil }
        switch level {
        case 2, 3: return "one-hand"
        case 4: return "eyes"
        default: return nil
        }
    }

    /// Whether the plan offers the next level today: it holds balance work, the level is below the top, and four
    /// weeks have passed since the level was set or last offered (the plan's start when never).
    public static func offersStepUp(_ plan: StudioPlan, today: String) -> Bool {
        guard plan.setup.wantsBalance, clamped(plan.setup.balanceLevel) < levels.upperBound,
              let days = StudioDay.days(from: plan.setup.balanceLevelSince ?? plan.startDay, to: today) else {
            return false
        }
        return days >= stepUpWeeks * 7
    }

    /// The plan with its balance blocks at the next level from `today` (the setup keeps the level and the day).
    /// Every balance block from the current week on, in the templates and the week overrides, is rebuilt at its own
    /// length. Weeks already behind the wearer keep what they held: each is pinned as an override first, so the plan
    /// page and the history still show the level that was trained.
    public static func steppedUp(_ plan: StudioPlan, today: String) -> StudioPlan {
        var out = plan
        let current = plan.weekIndex(of: today) ?? (today < plan.startDay ? 0 : plan.totalWeeks)
        for w in 0..<min(current, plan.totalWeeks) where out.overrides[w] == nil {
            let held = plan.week(w)
            if held.contains(where: { $0.reasons.contains(.balance) }) { out.overrides[w] = held }
        }
        let level = min(levels.upperBound, clamped(plan.setup.balanceLevel) + 1)
        out.setup.balanceLevel = level
        out.setup.balanceLevelSince = today
        let withMobility = plan.goals.goals.contains { $0.kind == .mobility }
        func rebuilt(_ s: StudioSession) -> StudioSession {
            guard s.reasons.contains(.balance), case .mobility = s.content else { return s }
            var made = SolverContent.balance(id: s.id, weekday: s.weekday, minutes: s.minutes, serves: s.serves,
                                             primaryId: plan.goals.primary?.id, withMobility: withMobility,
                                             level: level)
            made.startMinute = s.startMinute
            made.reasons = s.reasons
            return made
        }
        for p in out.phases.indices { out.phases[p].template = out.phases[p].template.map(rebuilt) }
        for (k, week) in out.overrides where k >= current { out.overrides[k] = week.map(rebuilt) }
        return out
    }

    /// "Not yet": the offer waits another `stepUpWeeks`.
    public static func postponed(_ plan: StudioPlan, today: String) -> StudioPlan {
        var out = plan
        out.setup.balanceLevelSince = today
        return out
    }
}
