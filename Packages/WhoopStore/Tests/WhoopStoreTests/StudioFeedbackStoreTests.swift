import XCTest
@testable import WhoopStore
import StrandTraining

final class StudioFeedbackStoreTests: XCTestCase {

    private let run = StudioSession(id: "r1", family: .running, effort: .easy, title: "Easy run", weekday: .monday,
                                    minutes: 30, content: .rest)

    func testAnsweringAgainReplacesTheEarlierAnswer() async throws {
        let store = try await WhoopStore.inMemory()
        let first = StudioFeedback.feeling(planId: "P", day: "2026-12-14", session: run, value: -1, createdAt: 1)
        let again = StudioFeedback.feeling(planId: "P", day: "2026-12-14", session: run, value: 2, createdAt: 2)
        XCTAssertEqual(first.id, again.id, "the id names the plan, the day and the session")
        try await store.upsertStudioFeedback(first)
        try await store.upsertStudioFeedback(again)
        let rows = try await store.studioFeedback(planId: "P")
        XCTAssertEqual(rows, [again])
        XCTAssertEqual(rows.first?.family, .running)
    }

    func testAnAnswerOutsideItsValuesIsRefused() async throws {
        let store = try await WhoopStore.inMemory()
        let stored = try await store.upsertStudioFeedback(
            StudioFeedback.feeling(planId: "P", day: "2026-12-14", session: run, value: 3, createdAt: 1))
        XCTAssertFalse(stored)
        let week = StudioFeedback(id: "week:P:0", planId: "P", day: "2026-12-20", kind: .week, value: 2, createdAt: 1)
        let storedWeek = try await store.upsertStudioFeedback(week)
        XCTAssertFalse(storedWeek)
        let rows = try await store.studioFeedback(planId: "P")
        XCTAssertTrue(rows.isEmpty)
    }

    func testReadsByDayRangeAndDeletes() async throws {
        let store = try await WhoopStore.inMemory()
        for (day, value) in [("2026-12-13", 1), ("2026-12-14", 0), ("2026-12-21", -2)] {
            try await store.upsertStudioFeedback(
                StudioFeedback.feeling(planId: "P", day: day, session: run, value: value, createdAt: 1))
        }
        let week = try await store.studioFeedback(from: "2026-12-14", to: "2026-12-20")
        XCTAssertEqual(week.map(\.day), ["2026-12-14"])
        try await store.deleteStudioFeedback(id: "feeling:P:2026-12-14:r1")
        let left = try await store.studioFeedback(planId: "P")
        XCTAssertEqual(left.map(\.day), ["2026-12-13", "2026-12-21"])
    }
}
