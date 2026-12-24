import Foundation
import XCTest
import StrandTraining
import WhoopStore
@testable import NoopCore

/// The readers that used to guess the plan on their own now read the one plan (`PlannedWeek`, Q76): Today's
/// session ("a committed coach session, else a routine") and the diet plan's training days (by family and intent).
final class PlannedWeekReadersTests: XCTestCase {
    private let monday = "2026-11-30"

    private func routinePlan(_ store: WhoopStore, weekday: TrainingWeekday) async throws -> TrainingRoutine {
        let program = TrainingProgram(title: "Plan", kind: .strength, isActive: true)
        var routine = TrainingRoutine(title: "Push day")
        routine.programId = program.id
        var withWeek = program
        withWeek.schedule = [weekday: [routine.id]]
        try await store.upsertTrainingPlan(withWeek, routines: [routine])
        return routine
    }

    private func coach(_ day: String, title: String, intent: PlannedDay.Intent, family: PlannedDay.Family?,
                       status: PlannedDay.Status = .planned) -> PlannedDay {
        PlannedDay(id: UUID().uuidString, day: day, source: .coach, intent: intent, family: family, title: title,
                   status: status, createdAt: 1, updatedAt: 1)
    }

    func testTodayReadsCoachFirstElseRoutine() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await routinePlan(store, weekday: .monday)
        let now = 1_796_000_000
        var today = await TrainingGuidanceReader.plannedToday(store: store, today: monday, now: now, firstWeekday: 2)
        XCTAssertEqual(today?.source, .routine)
        XCTAssertEqual(today?.title, "Push day")
        let session = coach(monday, title: "Zone 2 ride", intent: .hard, family: .cycling)
        try await store.upsertPlannedDays([session])
        today = await TrainingGuidanceReader.plannedToday(store: store, today: monday, now: now, firstWeekday: 2)
        XCTAssertEqual(today?.id, session.id, "a committed coach session comes before the routine")
        var options = TrainingGuidanceReader.Options(maxHR: 190, sex: "")
        TrainingGuidanceReader.apply(try XCTUnwrap(today), to: &options)
        XCTAssertEqual(options.plannedProposalId?.uuidString, session.id)
        XCTAssertTrue(options.plannedHard)
        // A suggestion nobody agreed to is not the session.
        try await store.upsertPlannedDays([coach(monday, title: "Run", intent: .easy, family: .running,
                                                 status: .proposed)])
        today = await TrainingGuidanceReader.plannedToday(store: store, today: monday, now: now, firstWeekday: 2)
        XCTAssertEqual(today?.id, session.id)
    }

    func testARoutineSetsOnlyTheTitleAPlannerIntentCarries() {
        let routine = PlannedDay(id: "r", day: monday, source: .routine, intent: .moderate, family: .strength,
                                 title: "Push", createdAt: 1, updatedAt: 1)
        var options = TrainingGuidanceReader.Options(maxHR: 190, sex: "")
        TrainingGuidanceReader.apply(routine, to: &options)
        XCTAssertEqual(options.plannedTitle, "Push")
        XCTAssertFalse(options.plannedModerate, "a routine's derived intent is nobody's choice")
        XCTAssertFalse(options.plannedHard)
        let run = PlannedDay(id: "x", day: monday, source: .runPlan, intent: .moderate, family: .running,
                             title: "Tempo", createdAt: 1, updatedAt: 1)
        TrainingGuidanceReader.apply(run, to: &options)
        XCTAssertTrue(options.plannedModerate)
    }

    func testDietDaysReadFamilyAndIntentNotWords() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await routinePlan(store, weekday: .wednesday)
        try await store.upsertPlannedDays([
            // A strength session the coach named in Spanish: no word list would have matched it reliably.
            coach(monday, title: "Sesión de pesas", intent: .moderate, family: .strength),
            coach("2026-12-01", title: "Kraft", intent: .easy, family: .walking),
            coach("2026-12-04", title: "Intervalle", intent: .hard, family: .running),
            coach("2026-12-05", title: "Gym", intent: .hard, family: .strength, status: .skipped),
        ])
        let days = await DietTrainingPlan.days(store: store, today: monday, weekStart: .monday)
        XCTAssertEqual(Set(days.filter { $0 >= monday && $0 <= "2026-12-06" }),
                       Set([monday, "2026-12-02", "2026-12-04"]))
        XCTAssertFalse(days.contains("2026-11-25"),
                       "a routine is never projected into the past, where the logged workouts say what happened")
    }
}

/// "Enough?" counts the same weeks as the plan: a Monday week starts on Monday (it started on the Sunday before).
final class GuidanceWeekStartTests: XCTestCase {
    func testWeekStartFollowsThePlanRule() {
        XCTAssertEqual(TrainingGuidanceReader.weekStart("2026-11-30", firstWeekday: 2), "2026-11-30")
        XCTAssertEqual(TrainingGuidanceReader.weekStart("2026-12-06", firstWeekday: 2), "2026-11-30")
        XCTAssertEqual(TrainingGuidanceReader.weekStart("2026-12-02", firstWeekday: 1), "2026-11-29")
        XCTAssertEqual(TrainingGuidanceReader.weekStart("2026-11-29", firstWeekday: 1), "2026-11-29")
    }
}
