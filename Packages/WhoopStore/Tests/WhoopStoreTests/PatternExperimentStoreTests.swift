import XCTest
@testable import WhoopStore

/// The suggestion table: every field round-trips (the optional ones empty and filled), a write replaces the row of the
/// same id instead of adding a second one, and the newest offer reads first.
final class PatternExperimentStoreTests: XCTestCase {
    func testRowsRoundTripAndAWriteReplacesTheSameId() async throws {
        let store = try await WhoopStore.inMemory()
        let offered = PatternExperimentRow(id: "alcohol|recovery|1|", feature: "alcohol", outcome: "recovery", lag: 1,
                                           condition: nil, intended: false, state: "offered", offeredDay: "2026-12-01")
        try await store.upsertPatternExperiment(offered)
        let first = try await store.patternExperiments()
        XCTAssertEqual(first, [offered])

        var finished = offered
        finished.state = "finished"
        finished.decidedDay = "2026-12-02"
        finished.startDay = "2026-12-02"
        finished.endDay = "2026-12-15"
        finished.verdict = "helped"
        finished.difference = 6.5
        finished.keptDays = 12
        finished.knownDays = 13
        finished.reason = "Only on weekends anyway"
        finished.condition = "day.free_evening"
        try await store.upsertPatternExperiment(finished)
        let second = try await store.patternExperiments()
        XCTAssertEqual(second, [finished])
    }

    func testTheNewestOfferReadsFirst() async throws {
        let store = try await WhoopStore.inMemory()
        for (id, day) in [("a", "2026-10-01"), ("b", "2026-12-01"), ("c", "2026-11-01")] {
            try await store.upsertPatternExperiment(PatternExperimentRow(
                id: id, feature: "f", outcome: "o", lag: 1, condition: nil, intended: true, state: "offered",
                offeredDay: day))
        }
        let ids = try await store.patternExperiments().map(\.id)
        XCTAssertEqual(ids, ["b", "c", "a"])
    }
}
