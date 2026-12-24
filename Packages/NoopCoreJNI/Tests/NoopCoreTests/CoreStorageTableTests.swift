import XCTest
import WhoopStore
@testable import NoopCore

final class CoreStorageTableTests: XCTestCase {
    func testATableAnswersWithItsKeyAndAnIndexPastTheEndWithTheCountAlone() async throws {
        let store = try await WhoopStore.inMemory()
        let first = await CoreStorage.table(store: store, index: 0)
        XCTAssertEqual(first, .init(count: WhoopStore.footprintTableCount, key: "hr", rows: 0, bytes: nil))
        let past = await CoreStorage.table(store: store, index: 99)
        XCTAssertEqual(past, .init(count: WhoopStore.footprintTableCount, key: nil, rows: nil, bytes: nil))
    }
}
