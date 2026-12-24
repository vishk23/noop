import Foundation
import XCTest
import WhoopStore
import StrandCore
@testable import NoopCore

/// The remembered facts (`coach.memory.*`) and the semantic memory (`coach.semantic.*`) are two op families: a shared
/// prefix once sent Android's Add, Edit and Delete to the semantic router, which answered "unknown" (review 2026-12-12).
@MainActor
final class CoachMemoryOpsTests: XCTestCase {
    func testTheFactOpsReachTheRememberedFacts() async throws {
        CoreCoach.resetForTesting()
        defer { CoachMemory.shared.clearAll(); CoreCoach.resetForTesting() }
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        CoachMemory.shared.clearAll()

        let added = await CoreCoach.run("coach.memory.add", args: ["text": "Knee surgery in 2024", "category": "health"],
                                        reader: reader)
        let facts = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(added.utf8)) as? [String: Any])["facts"]
            as? [[String: Any]]
        XCTAssertEqual(facts?.compactMap { $0["text"] as? String }, ["Knee surgery in 2024"])

        let cleared = await CoreCoach.run("coach.memory.clear", args: [:], reader: reader)
        XCTAssertTrue(cleared.contains(#""facts":[]"#), cleared)
    }

    func testTheSemanticOpsAnswerStatus() async throws {
        CoreCoach.resetForTesting()
        defer { CoreCoach.resetForTesting() }
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let status = await CoreCoach.run("coach.semantic.status", args: [:], reader: reader)
        XCTAssertTrue(status.contains(#""enabled""#), status)
    }
}
