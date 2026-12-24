import Foundation
import XCTest
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore
@testable import NoopCore

/// Android's `plan.week`, `plan.day.*` and `training.week` (Training Load plan Q76).
@MainActor
final class CoreTrainingWeekTests: XCTestCase {
    private func reader(_ store: WhoopStore) -> StoreReader {
        StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
    }

    func testPlanWeekHonoursTheWeekStartAndNamesThePrimary() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertPlannedDays([
            PlannedDay(id: "c", day: "2026-11-29", source: .coach, intent: .hard, family: .running, title: "Intervals",
                       createdAt: 1, updatedAt: 1)])
        let sunday = await CoreTrainingWeek.plannedWeek(["firstWeekday": 1, "day": "2026-12-02"], store: store)
        XCTAssertEqual(sunday.start, "2026-11-29")
        XCTAssertEqual(sunday.weekStart, "sunday")
        XCTAssertEqual(sunday.days.first?.primaryId, "c")
        XCTAssertEqual(sunday.days.first?.trainingForDiet, true)
        let monday = await CoreTrainingWeek.plannedWeek(["firstWeekday": 2, "day": "2026-12-02"], store: store)
        XCTAssertEqual(monday.start, "2026-11-30")
        XCTAssertTrue(monday.days.allSatisfy { $0.items.isEmpty })
    }

    func testRunAndWalkEntriesAreWritableCoachAndRoutineAreNot() async throws {
        let store = try await WhoopStore.inMemory()
        let saved = await CoreTrainingWeek.save(["source": "walkPlan", "day": "2026-12-01", "intent": "easy",
                                                 "family": "walking", "title": "Brisk walk", "durationMin": 30],
                                                store: store)
        let id = try XCTUnwrap(saved?.id)
        let moved = await CoreTrainingWeek.save(["id": id, "source": "walkPlan", "day": "2026-12-03",
                                                 "status": "moved"], store: store)
        XCTAssertEqual(moved?.movedFrom, "2026-12-01")
        XCTAssertEqual(moved?.title, "Brisk walk", "fields not passed keep their stored value")
        let coach = await CoreTrainingWeek.save(["source": "coach", "day": "2026-12-01"], store: store)
        XCTAssertNil(coach)
        let routine = await CoreTrainingWeek.save(["source": "routine", "day": "2026-12-01"], store: store)
        XCTAssertNil(routine)
        let badDay = await CoreTrainingWeek.save(["source": "walkPlan", "day": "not a day"], store: store)
        XCTAssertNil(badDay)
        try await store.upsertPlannedDays([PlannedDay(id: "coach-1", day: "2026-12-01", source: .coach, intent: .easy,
                                                      title: "Ride", createdAt: 1, updatedAt: 1)])
        let takeover = await CoreTrainingWeek.save(["id": "coach-1", "source": "walkPlan", "day": "2026-12-01"],
                                                   store: store)
        XCTAssertNil(takeover, "a coach row is never taken over")
        let deletedCoach = await CoreTrainingWeek.delete(["id": "coach-1"], store: store)
        XCTAssertFalse(deletedCoach)
        let listed = await CoreTrainingWeek.list(["from": "2026-12-01", "to": "2026-12-07", "source": "walkPlan"],
                                                 store: store)
        XCTAssertEqual(listed.map(\.id), [id])
        let deleted = await CoreTrainingWeek.delete(["id": id], store: store)
        XCTAssertTrue(deleted)
    }

    func testMovingAnEntryMakesItMovedAndOnlyPlanStatusesAreAccepted() async throws {
        let store = try await WhoopStore.inMemory()
        let saved = await CoreTrainingWeek.save(["source": "runPlan", "day": "2026-12-01", "title": "Easy run"],
                                                store: store)
        let id = try XCTUnwrap(saved?.id)
        XCTAssertEqual(saved?.status, "planned")
        let moved = await CoreTrainingWeek.save(["id": id, "source": "runPlan", "day": "2026-12-02"], store: store)
        XCTAssertEqual(moved?.status, "moved", "a new day without a status reads as moved")
        XCTAssertEqual(moved?.movedFrom, "2026-12-01")
        let movedAgain = await CoreTrainingWeek.save(["id": id, "source": "runPlan", "day": "2026-12-04"], store: store)
        XCTAssertEqual(movedAgain?.movedFrom, "2026-12-01", "the first planned day is kept")
        for bad in ["proposed", "declined", "nonsense"] {
            let refused = await CoreTrainingWeek.save(["id": id, "source": "runPlan", "day": "2026-12-04",
                                                       "status": bad], store: store)
            XCTAssertNil(refused, "\(bad) is not a run-plan status")
        }
        let done = await CoreTrainingWeek.save(["id": id, "source": "runPlan", "day": "2026-12-04", "status": "done"],
                                               store: store)
        XCTAssertEqual(done?.status, "done")
    }

    func testTheWeekStartDefaultsToTheSettingRuleNotTheDeviceCalendar() {
        XCTAssertEqual(CoreTrainingWeek.weekStart([:]), .monday)
        XCTAssertEqual(CoreTrainingWeek.weekStart(["weekStartsOn": "sunday"]), .sunday)
        XCTAssertEqual(CoreTrainingWeek.weekStart(["firstWeekday": 1]), .sunday)
    }

    func testTrainingWeekOnANewStore() async throws {
        let store = try await WhoopStore.inMemory()
        let options = TrainingGuidanceReader.Options(maxHR: 190, sex: "male")
        let week = await TrainingWeekReader.read(reader: reader(store), days: [], options: options)
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(week.days.filter(\.isToday).count, 1)
        XCTAssertNil(week.cardio.band, "nothing to judge on a new store")
        XCTAssertEqual(week.enough?.target.minutesLow, WHOGuideline.minutesPerWeek, "start \(week.start)")
        let json = CoreRead.json(CoreTrainingWeek.wire(week))
        XCTAssertTrue(json.contains("\"learningDays\":28"))
    }
}
