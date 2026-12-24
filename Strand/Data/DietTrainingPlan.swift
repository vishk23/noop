import Foundation
import StrandTraining
import WhoopStore

/// The training planner's days as the diet plan reads them (owner, 2026-11-10): a day counts when the one plan
/// (`PlannedWeek`, Training Load plan Q76) holds strength work or a hard session on it that is still on (not
/// declined, skipped or only suggested), the days that use the most carbohydrate. A moved session counts on the day
/// it moved to. Read by family and intent (`PlannedDay.isTrainingDayForDiet`), never by words in the coach's free
/// text, so the wearer's language cannot change which days count. Passed to the core as `DietTrainingDays.planned`,
/// so the core reads no store. Shared with the Android core (`CoreFood`).
///
/// A routine of the active plans counts only from today (or from the day its plan was activated, when that is
/// later) onward: a plan is a promise about the days ahead, so its weekdays are never projected into the past, where
/// the logged workouts (`DietTrainingDays.logged`) say what happened (decisions 2026-11-30).
enum DietTrainingPlan {
    /// Days before and after today the planned training days are read for: the diet's expenditure window behind
    /// and the coming weeks the Food page shows ahead.
    static let daysBack = 60
    static let daysAhead = 21

    static func days(store: WhoopStore, today: String, weekStart: TrainingWeekStart) async -> Set<String> {
        let from = PlannedWeek.addDays(today, -daysBack)
        let to = PlannedWeek.addDays(today, daysAhead)
        let plan = (try? await store.trainingPlan(weekStartsOn: weekStart)) ?? TrainingPlan()
        let programs = (try? await store.trainingPrograms()) ?? []
        let kinds = Dictionary(programs.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
        let starts = Dictionary(programs.compactMap { p in p.block?.startedOn.map { (p.id, $0) } },
                                uniquingKeysWith: { first, _ in first })
        let entries = (try? await store.plannedDays(from: from, to: to)) ?? []
        return days(from: from, to: to, weekStart: weekStart, plan: plan, programKinds: kinds, entries: entries,
                    today: today, programStarts: starts)
    }

    /// The pure half: every day from `from` through `to` whose planned week holds diet training. A routine counts
    /// only on a day at or after both `today` and its plan's activation day (`programStarts`, by plan id).
    static func days(from: String, to: String, weekStart: TrainingWeekStart, plan: TrainingPlan,
                     programKinds: [UUID: TrainingProgramKind], entries: [PlannedDay], today: String,
                     programStarts: [UUID: String] = [:]) -> Set<String> {
        let programOfRoutine = Dictionary(plan.routines.compactMap { r in r.programId.map { (r.id, $0) } },
                                          uniquingKeysWith: { first, _ in first })
        let activated = { (item: PlannedDay) in item.routineId.flatMap { programOfRoutine[$0] }.flatMap { programStarts[$0] } }
        var out = Set<String>()
        var cursor = PlannedWeek.weekStart(containing: from, weekStart: weekStart)
        while cursor <= to {
            let week = PlannedWeek.resolve(containing: cursor, weekStart: weekStart, plan: plan,
                                           programKinds: programKinds, entries: entries, today: today)
            for day in week.days where day.day >= from && day.day <= to
                && day.countsForDiet(today: today, activatedOn: activated) {
                out.insert(day.day)
            }
            cursor = PlannedWeek.addDays(cursor, 7)
        }
        return out
    }

    /// The wearer's training week start (`TrainingWeekStart.stored`), the one the week strip and the guidance read.
    static func weekStart(defaults: UserDefaults = .standard) -> TrainingWeekStart {
        TrainingWeekStart.stored(defaults)
    }
}
