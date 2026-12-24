import Foundation

// MARK: - The walking plan and the simple running plan (Training Load plan §9.3 Paket 3, §9.7 Q69, Q73, Q75)
//
// Both are ladders of steps the wearer climbs one session at a time:
//   - the walking plan (Q69): minutes first, then a brisk block, then hills. Progress reads as "the same walk at a
//     lower pulse" or "a longer walk for the same effort", never as a pace target;
//   - the running plan's beginner tier (Q37): run and walk in turns on three days, the running share growing step
//     by step to thirty minutes in one go, with no intervals in its first eight weeks;
//   - the running plan's leisure tier: easy runs that grow in minutes, at least four in five easy, and one steadier
//     session a week once the plan is eight weeks old.
// The ladders are NOOP's own: no named programme is reproduced.
//
// Progress (Q37, Q39, Q75): the next step after two sessions of the current step that were done and not painful.
// After a break of more than seven days the step is repeated, after more than fourteen it goes two steps back. Every
// third week (beginners) or fourth week (otherwise) is a lighter week one step down. A session never runs more than
// 110 % of the longest session of the last thirty days, counted in time for beginners, with a floor after a long
// break (Frandsen et al. 2025; week-to-week limits are habit, not protection). The safety layer can hold every
// step (`TrainingSafety.Constraints.noProgression`), and the light week after a break offers a step down.
//
// Nothing here is stored but the plan's settings: the weeks are derived from them and from the entries the wearer
// marked done, so a plan never drifts from what happened.

/// One block of a session: a kind of effort for some minutes, repeated.
public struct LadderBlock: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Walking at an easy, conversational pace.
        case walk
        /// Walking briskly: breathing harder, still able to talk in short sentences.
        case briskWalk
        /// Walking uphill.
        case incline
        /// Running at an easy, conversational pace.
        case easyRun
        /// Running steadily: comfortably hard.
        case steadyRun
        /// Running hard, in blocks of a few minutes (the ambitious tier's intervals).
        case hardRun
    }

    public let kind: Kind
    public let minutes: Double
    public let repeats: Int

    public init(_ kind: Kind, _ minutes: Double, repeats: Int = 1) {
        self.kind = kind; self.minutes = minutes; self.repeats = max(1, repeats)
    }
}

/// One step of a ladder: the session the wearer does while on it.
public struct LadderStep: Codable, Equatable, Sendable {
    /// Stable key, "walk-3", "run-7".
    public let id: String
    public let intent: PlannedDay.Intent
    /// The session's blocks in order. A repeated pair is two blocks with the same `repeats`.
    public let blocks: [LadderBlock]

    public init(id: String, intent: PlannedDay.Intent, blocks: [LadderBlock]) {
        self.id = id; self.intent = intent; self.blocks = blocks
    }

    /// Whole minutes of the session.
    public var minutes: Int {
        Int((blocks.reduce(0) { $0 + $1.minutes * Double($1.repeats) }).rounded())
    }
}

/// The settings of a walking or running plan, kept as one JSON string per kind on both platforms.
public struct LadderPlan: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case walk, run

        public var source: PlannedDay.Source { self == .walk ? .walkPlan : .runPlan }
        public var family: PlannedDay.Family { self == .walk ? .walking : .running }
        /// The stored setting each plan is kept under.
        public var settingsKey: String { self == .walk ? "training.walkPlan" : "training.runPlan" }
    }

    public enum Tier: String, Codable, CaseIterable, Sendable {
        /// Walking: the one walking ladder. Running: run and walk in turns.
        case beginner
        /// Running only: easy runs that grow, one steadier session a week after eight weeks.
        case leisure
        /// Running only: weeks built towards a race (`RunWeekPlanner`, release B), no ladder.
        case ambitious
    }

    public var kind: Kind
    public var tier: Tier
    /// The weekdays sessions fall on.
    public var weekdays: [TrainingWeekday]
    /// The day the plan began, "yyyy-MM-dd".
    public var startedOn: String
    /// The step the wearer chose to start from (an experienced walker starts higher).
    public var startStep: Int
    /// The ambitious tier's race: its day ("yyyy-MM-dd") and distance (`RunAnchor.RaceDistance` raw value), and
    /// the running minutes a week the wearer starts from. Nil for every other tier.
    public var raceDay: String?
    public var raceDistance: String?
    public var startMinutes: Int?

    public init(kind: Kind, tier: Tier = .beginner, weekdays: [TrainingWeekday], startedOn: String, startStep: Int = 0,
                raceDay: String? = nil, raceDistance: String? = nil, startMinutes: Int? = nil) {
        self.kind = kind; self.tier = kind == .walk ? .beginner : tier
        self.weekdays = weekdays; self.startedOn = startedOn; self.startStep = max(0, startStep)
        self.raceDay = raceDay; self.raceDistance = raceDistance; self.startMinutes = startMinutes
    }

    /// Whole weeks from `day` to the race, nil without a race or after it.
    public func weeksToRace(from day: String) -> Int? {
        guard tier == .ambitious, let raceDay, let a = PlannedWeek.dayNumber(day), let b = PlannedWeek.dayNumber(raceDay),
              b >= a else { return nil }
        return (b - a) / 7
    }

    public func encoded() -> String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    public static func decode(_ raw: String?) -> LadderPlan? {
        guard let raw, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LadderPlan.self, from: data)
    }

    /// The ladder this plan climbs.
    public var ladder: [LadderStep] { LadderCatalog.ladder(kind: kind, tier: tier) }
}

/// The ladders themselves.
public enum LadderCatalog {
    public static func ladder(kind: LadderPlan.Kind, tier: LadderPlan.Tier) -> [LadderStep] {
        switch (kind, tier) {
        case (.walk, _): return walking
        case (.run, .beginner): return runWalk
        case (.run, .leisure): return easyRuns
        case (.run, .ambitious): return []
        }
    }

    /// Minutes, then a brisk block, then hills (Q69).
    public static let walking: [LadderStep] = {
        var steps: [LadderStep] = []
        for m in [15, 20, 25, 30, 35, 40] {
            steps.append(LadderStep(id: "walk-\(steps.count)", intent: .easy, blocks: [LadderBlock(.walk, Double(m))]))
        }
        let brisk: [(Double, Double, Int)] = [(3, 3, 4), (4, 2, 4), (6, 2, 3), (10, 3, 2)]
        for (on, off, n) in brisk {
            steps.append(LadderStep(id: "walk-\(steps.count)", intent: .moderate,
                                    blocks: [LadderBlock(.walk, 5), LadderBlock(.briskWalk, on, repeats: n),
                                             LadderBlock(.walk, off, repeats: n), LadderBlock(.walk, 5)]))
        }
        steps.append(LadderStep(id: "walk-\(steps.count)", intent: .moderate,
                                blocks: [LadderBlock(.walk, 5), LadderBlock(.briskWalk, 20), LadderBlock(.walk, 5)]))
        let hills: [(Double, Double, Int)] = [(3, 2, 4), (3, 2, 5), (5, 2, 4)]
        for (up, down, n) in hills {
            steps.append(LadderStep(id: "walk-\(steps.count)", intent: .moderate,
                                    blocks: [LadderBlock(.walk, 5), LadderBlock(.incline, up, repeats: n),
                                             LadderBlock(.walk, down, repeats: n), LadderBlock(.walk, 5)]))
        }
        steps.append(LadderStep(id: "walk-\(steps.count)", intent: .moderate,
                                blocks: [LadderBlock(.walk, 5), LadderBlock(.incline, 25), LadderBlock(.walk, 5)]))
        return steps
    }()

    /// Run and walk in turns after a five-minute walk, the running share growing to thirty minutes (Q37).
    public static let runWalk: [LadderStep] = {
        let pairs: [(Double, Double, Int)] = [(1, 2, 8), (1.5, 2, 7), (2, 2, 6), (3, 2, 5), (4, 2, 4), (5, 2, 4),
                                              (6, 2, 3), (8, 2, 3), (10, 2, 2), (12, 2, 2), (15, 2, 2)]
        var steps: [LadderStep] = []
        for (run, walk, n) in pairs {
            steps.append(LadderStep(id: "run-\(steps.count)", intent: .easy,
                                    blocks: [LadderBlock(.walk, 5), LadderBlock(.easyRun, run, repeats: n),
                                             LadderBlock(.walk, walk, repeats: n)]))
        }
        for m in [20.0, 25, 30] {
            steps.append(LadderStep(id: "run-\(steps.count)", intent: .easy,
                                    blocks: [LadderBlock(.walk, 5), LadderBlock(.easyRun, m), LadderBlock(.walk, 5)]))
        }
        return steps
    }()

    /// Easy runs growing in minutes (leisure tier).
    public static let easyRuns: [LadderStep] = [30.0, 35, 40, 45, 50, 55, 60].enumerated().map { i, m in
        LadderStep(id: "easy-\(i)", intent: .easy, blocks: [LadderBlock(.easyRun, m)])
    }

    /// The leisure tier's one steadier session a week, from the plan's ninth week on (Q37).
    public static let steadySession = LadderStep(id: "steady", intent: .moderate,
                                                 blocks: [LadderBlock(.easyRun, 10), LadderBlock(.steadyRun, 5, repeats: 3),
                                                          LadderBlock(.easyRun, 2, repeats: 3), LadderBlock(.easyRun, 5)])
}

/// Where the wearer stands on a ladder and what the coming days hold.
public enum LadderProgress {
    /// Sessions of a step done without pain before the next step (Q37).
    public static let sessionsPerStep = 2
    /// A break longer than this repeats the step (Q39).
    public static let repeatAfterDays = 7
    /// A break longer than this goes two steps back (Q39).
    public static let backAfterDays = 14
    /// No session runs more than this share of the longest of the last thirty days (Frandsen 2025, Q38).
    public static let singleSessionCap = 1.10
    /// The floor of that cap, in minutes, so a first session after a long break is still possible.
    public static let capFloorMinutes = 20
    /// The leisure tier's steadier session starts in this week of the plan (Q37).
    public static let steadyFromWeek = 9

    /// Evidence a done entry carries when the wearer said it hurt; such a session does not count toward the next
    /// step (Q37: two easy, pain-free sessions).
    public static let painEvidence = "pain"

    /// The step after replaying the plan's done entries, oldest first. `holdProgression` keeps the step where it is
    /// (the safety layer).
    public static func currentStep(plan: LadderPlan, done: [PlannedDay], today: String,
                                   holdProgression: Bool = false) -> Int {
        let last = max(0, plan.ladder.count - 1)
        var step = min(plan.startStep, last)
        var atStep = 0
        var previous: String?
        let sessions = done.filter { $0.source == plan.kind.source && $0.status == .done && $0.day >= plan.startedOn
                                       && $0.day <= today }
            .sorted { $0.day < $1.day }
        for entry in sessions {
            if let previous {
                let gap = PlannedWeek.dayNumber(entry.day).flatMap { d in PlannedWeek.dayNumber(previous).map { d - $0 } } ?? 0
                if gap > backAfterDays { step = max(0, step - 2); atStep = 0 }
                else if gap > repeatAfterDays { atStep = 0 }
            }
            previous = entry.day
            let painful = entry.completionEvidence?.contains(painEvidence) ?? false
            guard !painful else { atStep = 0; continue }
            atStep += 1
            if atStep >= sessionsPerStep && !holdProgression {
                step = min(step + 1, last); atStep = 0
            }
        }
        // A break still running at today counts the same way.
        if let previous, let gap = PlannedWeek.dayNumber(today).flatMap({ t in PlannedWeek.dayNumber(previous).map { t - $0 } }),
           gap > backAfterDays {
            step = max(0, step - 2)
        }
        return step
    }

    /// The plan's week number of `day`, 1 for the week it began.
    public static func planWeek(plan: LadderPlan, day: String) -> Int {
        guard let a = PlannedWeek.dayNumber(plan.startedOn), let b = PlannedWeek.dayNumber(day), b >= a else { return 1 }
        return (b - a) / 7 + 1
    }

    /// Whether `day` falls in a lighter week: every third week for beginners, every fourth otherwise (Q38).
    public static func isLighterWeek(plan: LadderPlan, day: String) -> Bool {
        let every = plan.tier == .beginner ? 3 : 4
        return planWeek(plan: plan, day: day) % every == 0
    }

    /// The longest step whose session stays within 110 % of the longest of the last thirty days, never below the
    /// floor (Q38, Q75: in time).
    public static func capped(step: Int, ladder: [LadderStep], longestRecentMinutes: Int?) -> Int {
        let cap = max(capFloorMinutes, Int((Double(longestRecentMinutes ?? 0) * singleSessionCap).rounded(.down)))
        var s = step
        while s > 0, ladder[s].minutes > cap { s -= 1 }
        return s
    }

    /// The plan's entries for the days `from` through `to`: one per plan weekday, at the current step, one step down
    /// in a lighter week or the light week after a break, within the 110 % cap. Ids are stable per day, so writing
    /// the same days twice replaces rather than adds.
    public static func entries(plan: LadderPlan, from: String, to: String, step: Int, longestRecentMinutes: Int?,
                               lightWeek: Bool = false, now: Int) -> [PlannedDay] {
        if plan.tier == .ambitious {
            return raceEntries(plan: plan, from: from, to: to, longestRecentMinutes: longestRecentMinutes,
                               lightWeek: lightWeek, now: now)
        }
        let ladder = plan.ladder
        guard !ladder.isEmpty, from <= to else { return [] }
        var out: [PlannedDay] = []
        var day = from
        while day <= to {
            if day >= plan.startedOn, plan.weekdays.contains(PlannedWeek.weekday(of: day)) {
                var s = min(step, ladder.count - 1)
                if lightWeek || isLighterWeek(plan: plan, day: day) { s = max(0, s - 1) }
                s = capped(step: s, ladder: ladder, longestRecentMinutes: longestRecentMinutes)
                var chosen = ladder[s]
                // Leisure: the last plan day of the week is the steadier session once the plan is old enough.
                if plan.kind == .run, plan.tier == .leisure, !lightWeek, planWeek(plan: plan, day: day) >= steadyFromWeek,
                   PlannedWeek.weekday(of: day) == plan.weekdays.max(by: { $0.rawValue < $1.rawValue }),
                   !isLighterWeek(plan: plan, day: day) {
                    chosen = LadderCatalog.steadySession
                }
                out.append(PlannedDay(id: "\(plan.kind.rawValue)Plan:\(day)", day: day, source: plan.kind.source,
                                      intent: chosen.intent, family: plan.kind.family, title: chosen.id,
                                      durationMin: chosen.minutes, detail: detail(chosen),
                                      createdAt: now, updatedAt: now))
            }
            day = PlannedWeek.addDays(day, 1)
        }
        return out
    }

    // MARK: The ambitious tier (release B)

    /// The planned running minutes of the plan's week `index` (0 the first): the start, grown and tapered by
    /// `RunWeekPlanner.weekMinutes` week by week, so every day of a week reads the same week.
    static func plannedWeekMinutes(plan: LadderPlan, index: Int) -> Int {
        let start = max(30, plan.startMinutes ?? 120)
        var minutes: Int?
        for i in 0...max(0, index) {
            let day = PlannedWeek.addDays(plan.startedOn, i * 7)
            minutes = RunWeekPlanner.weekMinutes(lastWeekMinutes: minutes, startMinutes: start, weekIndex: i,
                                                 weeksToRace: plan.weeksToRace(from: day)).minutes
        }
        return minutes ?? start
    }

    /// A planner session as a ladder step, so every surface guides it the same way.
    static func step(_ session: RunWeekPlanner.Session, minutes m: Int) -> LadderStep {
        let total = Double(m)
        switch session {
        case .easy, .long:
            return LadderStep(id: "race-\(session.rawValue)", intent: .easy, blocks: [LadderBlock(.easyRun, total)])
        case .threshold:
            return LadderStep(id: "race-threshold", intent: .moderate,
                              blocks: [LadderBlock(.easyRun, 10), LadderBlock(.steadyRun, max(10, total - 20)),
                                       LadderBlock(.easyRun, 10)])
        case .intervals:
            let n = max(3, min(8, (m - 15) / 5))
            return LadderStep(id: "race-intervals", intent: .hard,
                              blocks: [LadderBlock(.easyRun, 10), LadderBlock(.hardRun, 3, repeats: n),
                                       LadderBlock(.easyRun, 2, repeats: n), LadderBlock(.easyRun, 5)])
        }
    }

    static func raceEntries(plan: LadderPlan, from: String, to: String, longestRecentMinutes: Int?,
                            lightWeek: Bool, now: Int) -> [PlannedDay] {
        var out: [PlannedDay] = []
        var day = max(from, plan.startedOn)
        while day <= to {
            if let raceDay = plan.raceDay, day >= raceDay { break }
            let weekday = PlannedWeek.weekday(of: day)
            if plan.weekdays.contains(weekday) {
                let index = planWeek(plan: plan, day: day) - 1
                let last = index > 0 ? plannedWeekMinutes(plan: plan, index: index - 1) : nil
                let week = RunWeekPlanner.week(kind: .ambitious, days: plan.weekdays, lastWeekMinutes: last,
                                               startMinutes: max(30, plan.startMinutes ?? 120),
                                               longestRecentMinutes: longestRecentMinutes, weekIndex: index,
                                               weeksToRace: plan.weeksToRace(from: day))
                if let d = week.days.first(where: { $0.weekday == weekday }) {
                    // The light week after a break keeps every session easy.
                    let session = lightWeek && d.session != .long ? .easy : d.session
                    let chosen = step(session, minutes: d.minutes)
                    out.append(PlannedDay(id: "\(plan.kind.rawValue)Plan:\(day)", day: day, source: plan.kind.source,
                                          intent: chosen.intent, family: plan.kind.family, title: chosen.id,
                                          durationMin: chosen.minutes, detail: detail(chosen),
                                          createdAt: now, updatedAt: now))
                }
            }
            day = PlannedWeek.addDays(day, 1)
        }
        return out
    }

    /// The step as the entry's `detail`: its blocks as JSON, so every surface (and the watch) can guide it. Keys
    /// sorted, so the same step always gives the same text and a sync can tell an unchanged day.
    public static func detail(_ step: LadderStep) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(step)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// The step an entry's `detail` holds, nil when it holds none.
    public static func step(of entry: PlannedDay) -> LadderStep? {
        guard let data = entry.detail?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LadderStep.self, from: data)
    }
}
