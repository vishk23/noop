import XCTest
@testable import WhoopStore

/// The phone's unlocks and locks, kept so the sleep detector can read the wearer as awake while the phone was in use.
final class PhoneUseEventStoreTests: XCTestCase {
    func testEventsAreReadBackInTimeOrderInsideTheWindow() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.recordPhoneUse(ts: 3_000, unlocked: false)
        try await store.recordPhoneUse(ts: 1_000, unlocked: true)
        try await store.recordPhoneUse(ts: 9_000, unlocked: true)
        let events = try await store.phoneUseEvents(from: 0, to: 5_000)
        XCTAssertEqual(events.map(\.ts), [1_000, 3_000])
        XCTAssertEqual(events.map(\.unlocked), [true, false])
    }

    func testTheSameEventTwiceIsKeptOnce() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.recordPhoneUse(ts: 1_000, unlocked: true)
        try await store.recordPhoneUse(ts: 1_000, unlocked: true)
        let events = try await store.phoneUseEvents(from: 0, to: 5_000)
        XCTAssertEqual(events.count, 1)
    }

}
