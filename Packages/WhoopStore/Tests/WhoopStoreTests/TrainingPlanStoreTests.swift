import XCTest
import GRDB
import StrandTraining
@testable import WhoopStore

/// Training Studio plans (v115): one row per plan, raw JSON with its status beside it.
final class TrainingPlanStoreTests: XCTestCase {
    private func plan(_ id: String, title: String = "Spring", createdAt: Int = 100, updatedAt: Int? = nil) -> StudioPlan {
        StudioPlan(id: id, title: title, goals: StudioGoalStack([]),
                   availability: StudioAvailability(days: [.init(weekday: .monday, minutes: 60)]),
                   setup: StudioSetup(), startDay: "2026-12-07",
                   phases: [StudioPhase(id: "p", kind: .base, weeks: 4, template: [])],
                   createdAt: createdAt, updatedAt: updatedAt)
    }

    /// v115 adds one table on a store that already holds data and leaves every existing row alone.
    func testV115AddsTheTrainingPlanTableWithoutTouchingOtherRows() throws {
        let dbQueue = try DatabaseQueue()
        try WhoopStore.makeMigrator().migrate(dbQueue, upTo: "v114-whoop4-aux-sample")
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO plannedDay (id, day, source, intent, title, status, createdAt, updatedAt)
                VALUES ('walkPlan:2026-12-07', '2026-12-07', 'walkPlan', 'easy', 'walk-0', 'planned', 1, 1)
                """)
            XCTAssertFalse(try db.tableExists("trainingPlan"))
        }
        try WhoopStore.makeMigrator().migrate(dbQueue)
        try dbQueue.read { db in
            XCTAssertTrue(try db.tableExists("trainingPlan"))
            XCTAssertEqual(try db.columns(in: "trainingPlan").map(\.name), ["id", "json", "status", "createdAt", "updatedAt"])
            XCTAssertEqual(try db.primaryKey("trainingPlan").columns, ["id"])
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trainingPlan"), 0)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT title FROM plannedDay"), "walk-0")
        }
    }

    func testSaveLoadRoundTripKeepsThePlanAndItsFirstCreation() async throws {
        let store = try await WhoopStore.inMemory()
        let first = plan("a", createdAt: 100)
        try await store.saveStudioPlan(first)
        let stored = try await store.studioPlan(id: "a")
        XCTAssertEqual(stored?.status, .draft, "a new plan starts as a draft")
        XCTAssertEqual(stored?.plan, first)

        var edited = first
        edited.title = "Spring, edited"
        edited.updatedAt = 200
        try await store.saveStudioPlan(edited)
        let again = try await store.studioPlan(id: "a")
        XCTAssertEqual(again?.plan?.title, "Spring, edited")
        XCTAssertEqual(again?.status, .draft, "saving without a status keeps the stored one")
        XCTAssertEqual(again?.createdAt, 100)
        XCTAssertEqual(again?.updatedAt, 200)
        let missing = try await store.studioPlan(id: "nope")
        XCTAssertNil(missing)
    }

    func testOnlyOnePlanIsActive() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.saveStudioPlan(plan("a"), status: .active)
        try await store.saveStudioPlan(plan("b"), status: .draft)
        let set = try await store.setStudioPlanStatus(id: "b", .active, now: 300)
        XCTAssertTrue(set)
        let active = try await store.activeStudioPlan()
        XCTAssertEqual(active?.id, "b")
        let resting = try await store.studioPlans(status: .resting)
        XCTAssertEqual(resting.map(\.id), ["a"], "the plan followed before rests")
        let all = try await store.studioPlans()
        XCTAssertEqual(all.map(\.id), ["a", "b"], "both changed at 300, then by id")
        XCTAssertEqual(all.first?.updatedAt, 300)
        let unknown = try await store.setStudioPlanStatus(id: "nope", .active, now: 300)
        XCTAssertFalse(unknown)
    }

    func testOnlyADraftCanBeDeleted() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.saveStudioPlan(plan("a"), status: .resting)
        try await store.saveStudioPlan(plan("b"))
        let followed = try await store.deleteStudioPlanDraft(id: "a")
        let draft = try await store.deleteStudioPlanDraft(id: "b")
        XCTAssertFalse(followed)
        XCTAssertTrue(draft)
        let left = try await store.studioPlans()
        XCTAssertEqual(left.map(\.id), ["a"])
    }

    func testRawRowsRoundTripUnread() async throws {
        let store = try await WhoopStore.inMemory()
        // A row of a newer schema the store cannot decode stays readable as JSON.
        let raw = StoredStudioPlan(id: "x", json: "{\"schema\":99}", status: .archived, createdAt: 1, updatedAt: 2)
        try await store.upsertStudioPlan(raw)
        let stored = try await store.studioPlan(id: "x")
        XCTAssertEqual(stored, raw)
        XCTAssertNil(stored?.plan)
    }

    func testRoutineSetsKeepTempoAndRepsInReserve() async throws {
        let store = try await WhoopStore.inMemory()
        let set = RoutineSetPlan(repsMin: 5, repsMax: 5, tempo: "3-1-1-0", targetRIR: 2)
        let routine = TrainingRoutine(title: "Lower", exercises: [
            RoutineExercise(exerciseId: "noop:barbell-back-squat", sets: [set, RoutineSetPlan(repsMin: 8)]),
        ])
        try await store.upsertTrainingRoutine(routine)
        let back = try await store.trainingRoutines().first { $0.id == routine.id }
        XCTAssertEqual(back?.exercises.first?.sets.first?.tempo, "3-1-1-0")
        XCTAssertEqual(back?.exercises.first?.sets.first?.targetRIR, 2)
        XCTAssertNil(back?.exercises.first?.sets.last?.tempo)
        XCTAssertNil(back?.exercises.first?.sets.last?.targetRIR)
    }
}
