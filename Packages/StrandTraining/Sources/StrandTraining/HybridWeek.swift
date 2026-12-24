import Foundation

// HybridWeek.swift — one week for strength and running together (Training Load plan §9.7 Q73; release B): no
// heavy leg session in the 48 hours before a key run (the long run, threshold or intervals), one shared time
// budget for the week, and in the two weeks before a race the strength sets follow the running taper. The
// planner only proposes: a conflict comes with the nearest day that would solve it, the wearer moves it.

public enum HybridWeek {

    public enum Item: Equatable, Sendable {
        /// A strength session; `legsHeavy` when it leans on the legs.
        case strength(legsHeavy: Bool, minutes: Int)
        /// A run; `key` for the long run, threshold or intervals.
        case run(key: Bool, minutes: Int)

        var minutes: Int {
            switch self { case .strength(_, let m), .run(_, let m): return m }
        }
    }

    public struct Planned: Equatable, Sendable {
        public let weekday: TrainingWeekday
        public let item: Item
        public init(weekday: TrainingWeekday, item: Item) { self.weekday = weekday; self.item = item }
    }

    public struct Conflict: Equatable, Sendable {
        /// The heavy leg day and the key run it sits too close before.
        public let strengthDay: TrainingWeekday
        public let runDay: TrainingWeekday
        /// The nearest weekday that clears the conflict without making a new one, nil when none does.
        public let moveTo: TrainingWeekday?
    }

    /// Days a heavy leg session keeps clear before a key run.
    public static let clearDays = 2

    /// Days from `a` forward to `b` in a week that wraps (Monday after Sunday).
    static func daysForward(_ a: TrainingWeekday, _ b: TrainingWeekday) -> Int {
        (b.rawValue - a.rawValue + 7) % 7
    }

    /// Whether a heavy leg session on `day` sits in the 48 hours before any key run.
    static func tooClose(_ day: TrainingWeekday, keyRuns: [TrainingWeekday]) -> TrainingWeekday? {
        keyRuns.first { let d = daysForward(day, $0); return d >= 1 && d <= clearDays }
    }

    /// The conflicts in a week, each with the nearest day that would solve it.
    public static func conflicts(_ week: [Planned]) -> [Conflict] {
        let keyRuns = week.compactMap { p -> TrainingWeekday? in
            if case .run(true, _) = p.item { return p.weekday } else { return nil }
        }
        let taken = Set(week.map(\.weekday))
        return week.compactMap { p in
            guard case .strength(true, _) = p.item, let run = tooClose(p.weekday, keyRuns: keyRuns) else { return nil }
            let candidates = TrainingWeekday.allCases
                .filter { !taken.contains($0) && tooClose($0, keyRuns: keyRuns) == nil && !keyRuns.contains($0) }
                .sorted { distance(p.weekday, $0) < distance(p.weekday, $1) }
            return Conflict(strengthDay: p.weekday, runDay: run, moveTo: candidates.first)
        }
    }

    private static func distance(_ a: TrainingWeekday, _ b: TrainingWeekday) -> Int {
        min(daysForward(a, b), daysForward(b, a))
    }

    /// Whether the week fits the time the wearer gave it (one shared budget for both).
    public static func fits(_ week: [Planned], budgetMinutes: Int) -> Bool {
        week.map(\.item.minutes).reduce(0, +) <= budgetMinutes
    }

    /// The strength sets in the two weeks before a race follow the running taper (`RunWeekPlanner.taperShares`):
    /// 70 % of them in the second-to-last week, 50 % in race week, at least one.
    public static func taperedSets(_ sets: Int, weeksToRace: Int?) -> Int {
        guard let w = weeksToRace else { return sets }
        let share: Double
        switch w {
        case 0: share = RunWeekPlanner.taperShares.raceWeek
        case 1: share = RunWeekPlanner.taperShares.secondToLast
        default: return sets
        }
        return max(1, Int((Double(sets) * share).rounded()))
    }

    // MARK: From the plan

    /// Whether a day's routines lean on the legs: more than half their sets work leg muscles (the rule
    /// `PlanReview` uses for heavy days back to back).
    public static func leansOnLegs(_ routines: [TrainingRoutine], exercises: [String: TrainingExercise]) -> Bool {
        var legs = 0.0, total = 0.0
        for routine in routines {
            for (muscleId, sets) in TrainingMuscleProjection.routine(routine, exercises: exercises) {
                total += sets
                if TrainingBodyRegion.forMuscle(muscleId) == .legs { legs += sets }
            }
        }
        return total > 0 && legs / total > 0.5
    }

    /// The week as the conflict check reads it: each weekday's routines and the running plan's days. A run is key
    /// when it is the long run or a harder session (`LadderProgress` steps "race-long", or an intent above easy).
    public static func planned(routines: [TrainingWeekday: [TrainingRoutine]], exercises: [String: TrainingExercise],
                               runs: [PlannedDay]) -> [Planned] {
        let strength = routines.filter { !$0.value.isEmpty }.map { day, list in
            Planned(weekday: day, item: .strength(legsHeavy: leansOnLegs(list, exercises: exercises), minutes: 0))
        }
        let running = runs.map { r in
            Planned(weekday: PlannedWeek.weekday(of: r.day),
                    item: .run(key: r.intent != .easy || r.title.hasSuffix("long"), minutes: r.durationMin ?? 0))
        }
        return (strength + running).sorted { $0.weekday.rawValue < $1.weekday.rawValue }
    }
}

/// The run and walk plans' days as the strength planner reads them (`PlanRequest.endurance`): which weekdays they
/// hold, and whether one is a key run by `HybridWeek.planned`'s rule. Only planned or moved days count.
public enum PlanEndurance {
    public static func days(_ planned: [PlannedDay]) -> [TrainingWeekday: Bool] {
        var out: [TrainingWeekday: Bool] = [:]
        for day in planned where day.status == .planned || day.status == .moved {
            guard day.source == .runPlan || day.source == .walkPlan else { continue }
            let key = day.source == .runPlan && (day.intent != .easy || day.title.hasSuffix("long"))
            out[PlannedWeek.weekday(of: day.day), default: false] = out[PlannedWeek.weekday(of: day.day)] == true || key
        }
        return out
    }
}
