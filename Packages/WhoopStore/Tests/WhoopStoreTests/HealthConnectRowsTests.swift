import GRDB
import XCTest
@testable import WhoopStore

/// A Health Connect import counts and writes only what is new or changed (DX23876/noop#72).
final class HealthConnectRowsTests: XCTestCase {
    private func row(_ values: [String: (any DatabaseValueConvertible)?]) -> HealthConnectRows.Row {
        values.mapValues { $0?.databaseValue ?? .null }
    }

    private func day(steps: Int? = 8_000, weight: Double? = 80) -> HealthConnectRows.Row {
        row(["deviceId": "health-connect", "day": "2026-12-01", "steps": steps, "weightKg": weight, "avgHr": nil])
    }

    private func run(end: Int = 3_600, notes: String? = nil, route: String? = nil) -> HealthConnectRows.Row {
        row(["deviceId": "health-connect", "startTs": 0, "sport": "Running", "endTs": end, "source": "health-connect",
             "durationS": Double(end), "notes": notes, "routePolyline": route])
    }

    private func importing(_ input: [String: [HealthConnectRows.Row]], _ store: WhoopStore) async throws -> [String: Int] {
        try await HealthConnectRows.store(input, in: store.registryWriter).mapValues(\.count)
    }

    func testAnUnchangedImportCountsNothingAndAnEditCountsOnce() async throws {
        let store = try await WhoopStore.inMemory()
        var first = try await importing(["appleDaily": [day()]], store)
        XCTAssertEqual(first, ["appleDaily": 1])
        first = try await importing(["appleDaily": [day()]], store)
        XCTAssertEqual(first, [:])
        first = try await importing(["appleDaily": [day(steps: 8_200)]], store)
        XCTAssertEqual(first, ["appleDaily": 1])
        first = try await importing(["appleDaily": [day(steps: 8_200)]], store)
        XCTAssertEqual(first, [:])
    }

    func testAValueThatWasNotReadKeepsTheStoredOne() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await importing(["appleDaily": [day()]], store)
        let changed = try await importing(["appleDaily": [day(steps: nil, weight: nil)]], store)
        XCTAssertEqual(changed, [:])
        let steps = try await store.registryWriter.read { try Int.fetchOne($0, sql: "SELECT steps FROM appleDaily") }
        XCTAssertEqual(steps, 8_000)
    }

    func testDerivedColumnsSurviveAnUnchangedAndAChangedImport() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await importing(["workout": [run()]], store)
        try await store.registryWriter.write { try $0.execute(sql: "UPDATE workout SET strain = 9.5, zonesJSON = '[]'") }
        let same = try await importing(["workout": [run()]], store)
        XCTAssertEqual(same, [:])
        let edited = try await importing(["workout": [run(end: 4_000)]], store)
        XCTAssertEqual(edited, ["workout": 1])
        let strain = try await store.registryWriter.read { try Double.fetchOne($0, sql: "SELECT strain FROM workout WHERE endTs = 4000") }
        XCTAssertEqual(strain, 9.5)
    }

    func testTwoRecordsOfOneSessionBecomeOneRowInEitherOrder() async throws {
        let store = try await WhoopStore.inMemory()
        let long = run(end: 3_700), detailed = run(notes: "Morning Run", route: "abc")
        let first = try await importing(["workout": [long, detailed]], store)
        XCTAssertEqual(first, ["workout": 1])
        let again = try await importing(["workout": [detailed, long]], store)
        XCTAssertEqual(again, [:])
        let kept = try await store.registryWriter.read { try Row.fetchOne($0, sql: "SELECT endTs, notes, routePolyline FROM workout") }
        XCTAssertEqual(kept?["endTs"], 3_700)
        XCTAssertEqual(kept?["notes"], "Morning Run")
        XCTAssertEqual(kept?["routePolyline"], "abc")
    }

    func testAnImportOfNothingWritesNothing() async throws {
        let store = try await WhoopStore.inMemory()
        let changed = try await importing(["appleDaily": [day(steps: nil, weight: nil)], "unknown": [day()]], store)
        XCTAssertEqual(changed, [:])
    }

    func testEveryNamedColumnExists() async throws {
        let store = try await WhoopStore.inMemory()
        for (name, table) in HealthConnectRows.tables {
            let columns = try await store.registryWriter.read { try $0.columns(in: name).map(\.name) }
            XCTAssertTrue(Set(table.key + table.owned).isSubset(of: columns), name)
        }
    }
}
