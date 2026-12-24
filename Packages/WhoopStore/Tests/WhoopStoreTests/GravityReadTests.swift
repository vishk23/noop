import XCTest
import WhoopProtocol
@testable import WhoopStore

/// `gravitySamples` returns exactly the stored rows of one device in a closed time range, oldest first, up to the
/// limit, with `dynAccel` nil where none was stored.
final class GravityReadTests: XCTestCase {
    private func store() async throws -> WhoopStore {
        let store = try await WhoopStore.inMemory()
        // Typed closures: Swift 6.3's solver times out on the untyped form.
        let mine: [GravitySample] = (0..<10).map { (k: Int) -> GravitySample in
            let dyn: Double? = k % 2 == 0 ? Double(k) / 100 : nil
            return GravitySample.finite(ts: 1_000 + k, x: Double(k) / 10, y: -0.5, z: 0.98, dynAccel: dyn)!
        }
        let other: [GravitySample] = (0..<10).map { (k: Int) -> GravitySample in
            GravitySample.finite(ts: 1_000 + k, x: 9, y: 9, z: 9)!
        }
        // Inserted newest first, so the order comes from the query, not from the insert.
        _ = try await store.insert(Streams(gravity: mine.reversed()), deviceId: "mine")
        _ = try await store.insert(Streams(gravity: other), deviceId: "other")
        return store
    }

    func testEveryRowOfTheDeviceComesBackOldestFirstWithItsValues() async throws {
        let rows = try await store().gravitySamples(deviceId: "mine", from: 0, to: Int.max, limit: Int.max)
        XCTAssertEqual(rows.map(\.ts), Array(1_000..<1_010))
        XCTAssertEqual(rows.map(\.x), (0..<10).map { Double($0) / 10 })
        XCTAssertTrue(rows.allSatisfy { $0.y == -0.5 && $0.z == 0.98 })
        XCTAssertEqual(rows.map(\.dynAccel), (0..<10).map { $0 % 2 == 0 ? Double($0) / 100 : nil })
    }

    func testTheRangeIsClosedAndTheLimitKeepsTheOldest() async throws {
        let store = try await store()
        let range = try await store.gravitySamples(deviceId: "mine", from: 1_003, to: 1_006, limit: Int.max)
        XCTAssertEqual(range.map(\.ts), [1_003, 1_004, 1_005, 1_006])
        let limited = try await store.gravitySamples(deviceId: "mine", from: 0, to: Int.max, limit: 3)
        XCTAssertEqual(limited.map(\.ts), [1_000, 1_001, 1_002])
        let none = try await store.gravitySamples(deviceId: "mine", from: 0, to: Int.max, limit: 0)
        XCTAssertTrue(none.isEmpty)
        let nobody = try await store.gravitySamples(deviceId: "nobody", from: 0, to: Int.max, limit: Int.max)
        XCTAssertTrue(nobody.isEmpty)
    }
}
