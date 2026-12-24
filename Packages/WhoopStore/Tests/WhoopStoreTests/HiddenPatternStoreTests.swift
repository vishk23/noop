import XCTest
@testable import WhoopStore

/// The hidden pattern table: rows round-trip, a replace drops what the run no longer found, and the reading order puts
/// confirmed finds before open ones and rejected ones last.
final class HiddenPatternStoreTests: XCTestCase {
    private func row(_ id: String, state: String, found: String, p: Double = 0.01, condition: String? = nil,
                     suggestable: Bool = true) -> HiddenPatternRow {
        HiddenPatternRow(id: id, feature: "alcohol", outcome: "recovery", lag: 1, condition: condition, effect: -9.5,
                         standardized: -0.6, pairs: 24, p: p, foundDay: found, forward: "[-8,-11.5]", state: state,
                         suggestable: suggestable, computedDay: "2026-12-12")
    }

    func testRowsRoundTripAndReplaceDropsOldOnes() async throws {
        let store = try await WhoopStore.inMemory()
        let first = [row("a", state: "hypothesis", found: "2026-10-01", condition: "weekend", suggestable: false),
                     row("b", state: "confirmed", found: "2026-09-01")]
        try await store.replaceHiddenPatterns(first)
        let read = try await store.hiddenPatterns()
        XCTAssertEqual(Set(read.map(\.id)), ["a", "b"])
        XCTAssertEqual(read.first { $0.id == "a" }, first[0], "every field round-trips, a nil condition and a false flag too")
        try await store.replaceHiddenPatterns([row("c", state: "rejected", found: "2026-11-01")])
        let replaced = try await store.hiddenPatterns()
        XCTAssertEqual(replaced.map(\.id), ["c"])
    }

    func testConfirmedComeFirstThenOpenThenRejectedNewestFirst() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceHiddenPatterns([
            row("rejected", state: "rejected", found: "2026-12-01"),
            row("open-old", state: "hypothesis", found: "2026-08-01"),
            row("open-new", state: "hypothesis", found: "2026-11-01"),
            row("confirmed", state: "confirmed", found: "2026-06-01"),
        ])
        let ids = try await store.hiddenPatterns().map(\.id)
        XCTAssertEqual(ids, ["confirmed", "open-new", "open-old", "rejected"])
    }
}
