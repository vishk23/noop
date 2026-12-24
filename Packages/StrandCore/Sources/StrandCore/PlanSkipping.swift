import Foundation
import StrandTraining
import WhoopStore

/// A plan's session on a day that will not happen or did not, with the wearer's reason (L6, every plan): stored as
/// the mark `PlannedWeek.skipMark` lays over the derived routine day. Both platforms write and read it here.
///
/// Analysis migration required: no. A mark the wearer sets; nothing derived changes.
public enum PlanSkipping {

    /// Marks `routineId` on `day` skipped with `reason`, or removes the mark (`undo`). False when the routine is not
    /// planned on that day or the write failed.
    public static func mark(store: WhoopStore, day: String, routineId: UUID, reason: PlanSkipReason?, undo: Bool,
                            weekStart: TrainingWeekStart, today: String,
                            now: Int = Int(Date().timeIntervalSince1970)) async -> Bool {
        let itemId = PlannedWeek.routineItemId(day: day, routineId: routineId)
        if undo { return (try? await store.deletePlannedDays(ids: [itemId])) != nil }
        guard let plan = try? await store.trainingPlan(weekStartsOn: weekStart) else { return false }
        let week = PlannedWeek.resolve(containing: day, weekStart: weekStart, plan: plan, entries: [], today: today)
        guard let item = week.days.first(where: { $0.day == day })?.items.first(where: { $0.id == itemId })
        else { return false }
        return (try? await store.upsertPlannedDays([PlannedWeek.skipMark(item, reason: reason, now: now)])) != nil
    }

    /// The routines marked skipped on `day`.
    public static func skipped(store: WhoopStore, day: String) async -> Set<UUID> {
        let marks = (try? await store.plannedDays(from: day, to: day, source: .routine)) ?? []
        return Set(marks.filter { $0.status == .skipped }.compactMap(\.routineId))
    }
}
