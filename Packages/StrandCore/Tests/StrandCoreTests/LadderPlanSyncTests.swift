import XCTest
import StrandTraining
import WhoopStore
@testable import StrandCore

/// The walking and running plan's coming days in the one plan (Q37, Q69, Q76).
final class LadderPlanSyncTests: XCTestCase {
    private let today = "2026-12-02"    // a Wednesday

    private func plan(_ weekdays: [TrainingWeekday] = [.monday, .wednesday, .saturday]) -> LadderPlan {
        LadderPlan(kind: .walk, weekdays: weekdays, startedOn: "2026-11-23")
    }

    func testWritesTheComingDaysAndFollowsTheDoneOnes() async throws {
        let store = try await WhoopStore.inMemory()
        // Two walks done last week: the plan is on its second step.
        let done = ["2026-11-23", "2026-11-25"].map {
            PlannedDay(id: "walkPlan:\($0)", day: $0, source: .walkPlan, intent: .easy, family: .walking,
                       title: "walk-0", durationMin: 15, status: .done, createdAt: 1, updatedAt: 1)
        }
        try await store.upsertPlannedDays(done)
        let result = await LadderPlanSync.sync(store: store, plan: plan(), today: today, holdProgression: false,
                                               lightWeek: false, now: 10)
        XCTAssertEqual(result?.step, 1)
        let ahead = try await store.plannedDays(from: today, to: "2026-12-16", source: .walkPlan)
        XCTAssertEqual(ahead.map(\.day), ["2026-12-02", "2026-12-05", "2026-12-07", "2026-12-09", "2026-12-12",
                                          "2026-12-14"], "two weeks ahead, today included")
        XCTAssertEqual(ahead.first?.title, "walk-1")
        // A second sync with nothing new writes nothing.
        let again = await LadderPlanSync.sync(store: store, plan: plan(), today: today, holdProgression: false,
                                              lightWeek: false, now: 11)
        XCTAssertEqual(again?.written, 0)
    }

    func testTheWearersAnswersStayAndDroppedWeekdaysGo() async throws {
        let store = try await WhoopStore.inMemory()
        _ = await LadderPlanSync.sync(store: store, plan: plan(), today: today, holdProgression: false,
                                      lightWeek: false, now: 10)
        let stored = try await store.plannedDay(id: "walkPlan:2026-12-05")
        var saturday = try XCTUnwrap(stored)
        saturday.status = .skipped
        try await store.upsertPlannedDays([saturday])
        // Saturday and Monday leave the plan; Friday joins.
        let changed = plan([.wednesday, .friday])
        let result = await LadderPlanSync.sync(store: store, plan: changed, today: today, holdProgression: false,
                                               lightWeek: false, now: 12)
        XCTAssertGreaterThan(result?.removed ?? 0, 0)
        let ahead = try await store.plannedDays(from: today, to: "2026-12-16", source: .walkPlan)
        XCTAssertTrue(ahead.contains { $0.day == "2026-12-04" }, "Friday is on the plan now")
        XCTAssertFalse(ahead.contains { $0.day == "2026-12-07" }, "an open Monday left with its weekday")
        XCTAssertEqual(ahead.first { $0.day == "2026-12-05" }?.status, .skipped, "an answered day stays")
        await LadderPlanSync.end(store: store, kind: .walk, today: today)
        let left = try await store.plannedDays(from: today, to: "2026-12-16", source: .walkPlan)
        XCTAssertEqual(left.map(\.status), [.skipped])
    }
}
