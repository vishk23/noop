import Foundation
import XCTest
import StrandCore
import WhoopProtocol
@testable import NoopCore

/// Android's running workout (#529) through the core's `ActiveWorkoutJournal`: the app hands over only the samples
/// that are new since its last store, the core appends them, and a relaunch reads the workout back. The snapshot an
/// older Android build left in SharedPreferences is moved into the journal once.
final class CoreWorkoutJournalTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoreWorkoutJournalTests-\(UUID().uuidString)", isDirectory: true)
        CoreWorkoutJournal.forgetAll()
    }

    override func tearDownWithError() throws {
        CoreWorkoutJournal.forgetAll()
        try? FileManager.default.removeItem(at: root)
    }

    private var dir: String { root.appendingPathComponent("workout", isDirectory: true).path }
    private let startMs: Int64 = 1_700_000_000_123

    private func samples(_ range: Range<Int>) -> [[Int]] {
        range.map { [1_700_000_001 + $0, 100 + $0 % 80] }
    }

    private func storeArgs(from: Int, samples: [[Int]], pausedAtMs: Int64? = nil, pausedDurationMs: Int64 = 0,
                           avgHr: Int = 120) -> [String: Any] {
        var args: [String: Any] = ["dir": dir, "from": from, "startMs": startMs, "sport": "Traditional Strength Training",
                                   "deviceId": "whoop-AA:BB", "avgHr": avgHr, "peakHr": 170, "liveStrain": 8.4,
                                   "pausedDurationMs": pausedDurationMs, "samples": samples]
        if let pausedAtMs { args["pausedAtMs"] = pausedAtMs }
        return args
    }

    private func call(_ op: String, _ args: [String: Any]) async throws -> [String: Any] {
        let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let answer = await CoreCall.run(op, json)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any], answer)
    }

    private func load(legacy: String? = nil) async throws -> (snapshot: [String: Any]?, removeLegacy: Bool) {
        var args: [String: Any] = ["dir": dir]
        if let legacy { args["legacy"] = legacy }
        let answer = try await call("workout.journal.load", args)
        return (answer["snapshot"] as? [String: Any], answer["removeLegacy"] as? Bool ?? false)
    }

    // MARK: - Store and load

    func testAFullStoreLoadsBackEveryFieldToTheMillisecond() async throws {
        let stored = try await call("workout.journal.store",
                                    storeArgs(from: 0, samples: samples(0..<60), pausedAtMs: 1_700_000_090_456,
                                              pausedDurationMs: 12_345))
        XCTAssertEqual(stored["stored"] as? Int, 60)
        CoreWorkoutJournal.forgetAll()   // a relaunch: nothing cached in the process
        let loaded = try await load().snapshot
        let snap = try XCTUnwrap(loaded)
        XCTAssertEqual((snap["startMs"] as? NSNumber)?.int64Value, startMs)
        XCTAssertEqual(snap["sport"] as? String, "Traditional Strength Training")
        XCTAssertEqual(snap["deviceId"] as? String, "whoop-AA:BB")
        XCTAssertEqual(snap["avgHr"] as? Int, 120)
        XCTAssertEqual(snap["peakHr"] as? Int, 170)
        XCTAssertEqual(snap["liveStrain"] as? Double, 8.4)
        XCTAssertEqual((snap["pausedAtMs"] as? NSNumber)?.int64Value, 1_700_000_090_456)
        XCTAssertEqual((snap["pausedDurationMs"] as? NSNumber)?.int64Value, 12_345)
        XCTAssertEqual(snap["samples"] as? [[Int]], samples(0..<60))
    }

    func testLaterStoresCarryOnlyTheNewSamples() async throws {
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<10)))
        let second = try await call("workout.journal.store", storeArgs(from: 10, samples: samples(10..<25), avgHr: 125))
        XCTAssertEqual(second["stored"] as? Int, 25)
        let third = try await call("workout.journal.store", storeArgs(from: 25, samples: [], avgHr: 126))
        XCTAssertEqual(third["stored"] as? Int, 25)
        CoreWorkoutJournal.forgetAll()
        let loaded = try await load().snapshot
        let snap = try XCTUnwrap(loaded)
        XCTAssertEqual(snap["samples"] as? [[Int]], samples(0..<25))
        XCTAssertEqual(snap["avgHr"] as? Int, 126)
    }

    func testAStoreThatDoesNotFollowWhatTheCoreHoldsAsksForEverything() async throws {
        // After a relaunch the core holds nothing in memory, so a partial store cannot be joined to anything.
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<10)))
        CoreWorkoutJournal.forgetAll()
        let partial = try await call("workout.journal.store", storeArgs(from: 10, samples: samples(10..<20)))
        XCTAssertEqual(partial["resend"] as? Bool, true)
        // A gap in the middle is refused the same way.
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<10)))
        let gap = try await call("workout.journal.store", storeArgs(from: 12, samples: samples(12..<20)))
        XCTAssertEqual(gap["resend"] as? Bool, true)
        // Nothing refused reached the files.
        CoreWorkoutJournal.forgetAll()
        let kept = try await load().snapshot
        XCTAssertEqual(kept?["samples"] as? [[Int]], samples(0..<10))
    }

    func testAnotherWorkoutNeverJoinsTheFirstOnesSamples() async throws {
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<10)))
        var next = storeArgs(from: 10, samples: samples(10..<20))
        next["startMs"] = startMs + 3_600_000
        let answer = try await call("workout.journal.store", next)
        XCTAssertEqual(answer["resend"] as? Bool, true)
    }

    func testAStoreWithoutAStartOrDirectoryIsRefused() async throws {
        var noStart = storeArgs(from: 0, samples: [])
        noStart["startMs"] = 0
        let refused = try await call("workout.journal.store", noStart)
        XCTAssertNotNil(refused["error"])
        let noDir = try await call("workout.journal.load", [:])
        XCTAssertNotNil(noDir["error"])
    }

    func testClearLeavesNoWorkout() async throws {
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<10)))
        let cleared = try await call("workout.journal.clear", ["dir": dir])
        XCTAssertEqual(cleared["ok"] as? Bool, true)
        let after = try await load().snapshot
        XCTAssertNil(after)
        // The next workout starts from nothing: a partial store is refused.
        let partial = try await call("workout.journal.store", storeArgs(from: 10, samples: samples(10..<20)))
        XCTAssertEqual(partial["resend"] as? Bool, true)
    }

    func testNothingStoredLoadsNoWorkoutAndKeepsNoKey() async throws {
        let result = try await load()
        XCTAssertNil(result.snapshot)
        XCTAssertFalse(result.removeLegacy)
    }

    // MARK: - The SharedPreferences snapshot of older Android builds

    /// The line format `ActiveWorkoutPersistence.encode` wrote (Kotlin, before the journal).
    private func legacyLine(startMs: String = "1700000000123", deviceId: String = "my-whoop",
                            samples: [String] = ["1700000001,120", "1700000061,145"],
                            pause: String = "\u{1F}1700000090000\u{1F}45000") -> String {
        let header = "v1\u{1F}\(startMs)\u{1F}133\u{1F}145\u{1F}8.4\u{1F}Tennis\u{1F}\(deviceId)" + pause
        return ([header] + samples).joined(separator: "\u{1E}")
    }

    func testAnOlderBuildsSnapshotMovesIntoTheJournalAndThenItsKeyMayGo() async throws {
        let first = try await load(legacy: legacyLine())
        XCTAssertTrue(first.removeLegacy)
        let snap = try XCTUnwrap(first.snapshot)
        XCTAssertEqual((snap["startMs"] as? NSNumber)?.int64Value, 1_700_000_000_123)
        XCTAssertEqual(snap["sport"] as? String, "Tennis")
        XCTAssertEqual(snap["deviceId"] as? String, "my-whoop")
        XCTAssertEqual(snap["avgHr"] as? Int, 133)
        XCTAssertEqual(snap["liveStrain"] as? Double, 8.4)
        XCTAssertEqual((snap["pausedAtMs"] as? NSNumber)?.int64Value, 1_700_000_090_000)
        XCTAssertEqual((snap["pausedDurationMs"] as? NSNumber)?.int64Value, 45_000)
        XCTAssertEqual(snap["samples"] as? [[Int]], [[1_700_000_001, 120], [1_700_000_061, 145]])
        // The journal holds it now: a relaunch without the key still finds the workout.
        CoreWorkoutJournal.forgetAll()
        let again = try await load().snapshot
        XCTAssertEqual(again?["sport"] as? String, "Tennis")
    }

    func testAnOlderSnapshotWithoutPauseFieldsAndWithATornLineStillMoves() async throws {
        let line = legacyLine(samples: ["1700000001,120", "1700000002,abc", "1700000003,999", "17000"], pause: "")
        let loaded = try await load(legacy: line).snapshot
        let snap = try XCTUnwrap(loaded)
        XCTAssertEqual(snap["samples"] as? [[Int]], [[1_700_000_001, 120]])
        XCTAssertNil(snap["pausedAtMs"])
        XCTAssertEqual((snap["pausedDurationMs"] as? NSNumber)?.int64Value, 0)
    }

    func testTheJournalsWorkoutWinsOverAnOlderKey() async throws {
        _ = try await call("workout.journal.store", storeArgs(from: 0, samples: samples(0..<5)))
        let result = try await load(legacy: legacyLine())
        XCTAssertTrue(result.removeLegacy)
        XCTAssertEqual(result.snapshot?["sport"] as? String, "Traditional Strength Training")
    }

    func testAnUnreadableKeyIsDroppedAndRestoresNothing() async throws {
        for garbage in ["not-our-format", legacyLine(startMs: "0"), legacyLine(deviceId: ""),
                        legacyLine().replacingOccurrences(of: "v1", with: "v2")] {
            let result = try await load(legacy: garbage)
            XCTAssertNil(result.snapshot, garbage)
            XCTAssertTrue(result.removeLegacy, garbage)
        }
    }

    func testAKeyThatCannotBeWrittenIsStillRestoredAndKept() async throws {
        // The journal's folder cannot be created (a file sits where it should be): the key must stay.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: dir))
        let result = try await load(legacy: legacyLine())
        XCTAssertEqual(result.snapshot?["sport"] as? String, "Tennis")
        XCTAssertFalse(result.removeLegacy)
    }

    // MARK: - The wire Kotlin speaks

    /// Kotlin's `ActiveWorkoutJournal` builds exactly this request (`ActiveWorkoutJournalTest` pins its side), and
    /// parses the answer pinned beside it; NOOP_UPDATE_TRAINING_FIXTURES=1 rewrites the answer.
    func testTheKotlinWireRoundTrips() async throws {
        var folder = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { folder.deleteLastPathComponent() }
        folder.appendPathComponent("android/app/src/test/resources/workout_journal")
        let request = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: folder.appendingPathComponent("store-request.json"))) as? [String: Any])
        var args = request
        args["dir"] = dir
        let stored = try await call("workout.journal.store", args)
        XCTAssertEqual(stored["stored"] as? Int,
                       (request["samples"] as? [Any])?.count)
        CoreWorkoutJournal.forgetAll()
        let answer = await CoreCall.run("workout.journal.load", #"{"dir":"\#(dir)"}"#)
        let file = folder.appendingPathComponent("load-answer.json")
        if ProcessInfo.processInfo.environment["NOOP_UPDATE_TRAINING_FIXTURES"] == "1" {
            try Data(answer.utf8).write(to: file)
        }
        let pinned = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
        let fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(answer.utf8)) as? NSDictionary)
        XCTAssertEqual(pinned, fresh)
    }
}
