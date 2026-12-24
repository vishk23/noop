import XCTest
import WhoopStore
@testable import NoopCore

/// The Android Settings pages reach the core's settings only through `CorePrefs`: known keys, Apple's ranges. The goal
/// keys live in the persisted goal image the goal code reads (`CoreGoalState`), the training keys in UserDefaults, and
/// what an earlier build left of the goal keys in UserDefaults moves into the image once.
@MainActor
final class CorePrefsTests: XCTestCase {
    private static let otherKeys = ["training.weightUnit", "training.newExerciseSets"]

    /// A session over a fresh store, as the Android app opens one before any Settings page reads. The keys a test
    /// touches leave UserDefaults with it.
    private func openStore() throws -> (store: WhoopStore, path: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            ShadowSession.stop()
            try? FileManager.default.removeItem(at: dir)
        }
        let path = dir.appendingPathComponent("core.sqlite").path
        XCTAssertEqual(ShadowSession.start(path: path, deviceId: "prefs-strap"), 0)
        let store = try XCTUnwrap(ShadowSession.storeAndPath?.store)
        return (store, path)
    }

    override func setUp() async throws {
        try await super.setUp()
        addTeardownBlock { CorePrefs.goalKeys.union(Self.otherKeys).forEach { UserDefaults.standard.removeObject(forKey: $0) } }
    }

    private func object(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], json)
    }

    private func goalKeysInDefaults() -> [String] {
        CorePrefs.goalKeys.filter { UserDefaults.standard.object(forKey: $0) != nil }.sorted()
    }

    /// The step tile's goal as `tile.facts` resolves it when the screen hands none in.
    private func tileTarget(_ key: String = "steps", extra: String = "") async throws -> Double? {
        let json = await CoreCall.run("tile.facts",
            #"{"key":"\#(key)","days":["2026-12-08"],"values":[5000],"today":"2026-12-08"\#(extra)}"#)
        return (try object(json)["target"] as? NSNumber)?.doubleValue
    }

    func testGoalSettingsLandInTheImageTheGoalCodeReads() async throws {
        let (store, _) = try openStore()
        for (key, value) in [("goals.limit.period", "1"), ("goals.limit.longTerm", "3"),
                             ("training.restWeekdays", "[7,2,2,9]"), ("goals.motivation.enabled", "false")] {
            let ok = await CoreCall.run("prefs.write", #"{"key":"\#(key)","value":\#(value)}"#)
            XCTAssertEqual(ok, #"{"ok":true}"#, key)
        }
        // The goal code (`GoalPrefs`, the weekly goals' limit) sees what Settings wrote, and UserDefaults holds none of it.
        let seen = try await CoreGoalState.change(store: store) { context in
            context.periods.commit(PeriodGoal(metric: .workouts, period: .week, target: 3), today: "2026-12-07")
            return (GoalPrefs.periodLimit, GoalPrefs.longTermLimit, GoalPrefs.restWeekdays, GoalPrefs.motivationEnabled,
                    context.periods.canAdd(PeriodGoal(metric: .sleepNights, period: .month, target: 10)))
        }
        XCTAssertEqual(seen.0, 1)
        XCTAssertEqual(seen.1, 3)
        XCTAssertEqual(seen.2, [2, 7])
        XCTAssertFalse(seen.3)
        XCTAssertEqual(seen.4, .limitReached)
        XCTAssertEqual(goalKeysInDefaults(), [])
        // A training key still goes to UserDefaults, where `TrainingPreferences` reads it.
        let sets = await CoreCall.run("prefs.write", #"{"key":"training.newExerciseSets","value":4}"#)
        XCTAssertEqual(sets, #"{"ok":true}"#)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "training.newExerciseSets"), 4)
    }

    func testStepGoalHasOneStoreForSettingsTilesAndTheGoalSync() async throws {
        let (store, _) = try openStore()
        let ok = await CoreCall.run("prefs.write", #"{"key":"momentum.stepGoal","value":8500}"#)
        XCTAssertEqual(ok, #"{"ok":true}"#)
        XCTAssertNil(UserDefaults.standard.object(forKey: "momentum.stepGoal"))
        var tile = try await tileTarget()
        XCTAssertEqual(tile, 8500)
        // The goal code reads the same value: the one-time move of Momentum's step goal into a daily goal takes it.
        let daily = try await CoreGoalState.change(store: store) { context -> GoalAction? in
            context.actions.migrateMomentumStepGoalIfNeeded()
            return context.actions.dailyStepGoal
        }
        guard case .steps(let minimum)? = daily?.requirement else { return XCTFail("no daily step goal") }
        XCTAssertEqual(minimum, 8500)
        // The daily goal changes; the goal sync keeps the key, and Settings and the tile follow it.
        var edited = try XCTUnwrap(daily)
        edited.requirement = .steps(minimum: 9000)
        let changed = edited
        try await CoreGoalState.change(store: store) { context in context.actions.upsert(changed) }
        tile = try await tileTarget()
        XCTAssertEqual(tile, 9000)
        let read = try object(await CoreCall.run("prefs.read", "{}"))
        XCTAssertEqual(read["momentum.stepGoal"] as? Int, 9000)
        // A goal the screen hands in still wins, and a measure without a stored goal has none.
        tile = try await tileTarget(extra: #","target":100"#)
        XCTAssertEqual(tile, 100)
        tile = try await tileTarget("rhr")
        XCTAssertNil(tile)
    }

    func testAdoptionCopiesALegacyValueOnlyWhereTheImageHasNone() async throws {
        let (store, _) = try openStore()
        try await CoreGoalState.change(store: store) { $0.preferences.set(12_000, forKey: "momentum.stepGoal") }
        // What a build between 2026-12-06 and this fix left in UserDefaults.
        UserDefaults.standard.set(4, forKey: "goals.limit.period")
        UserDefaults.standard.set(7_000, forKey: "momentum.stepGoal")
        UserDefaults.standard.set(true, forKey: "goals.introSeen")
        UserDefaults.standard.set(99, forKey: "goals.limit.longTerm")
        UserDefaults.standard.set("pounds", forKey: "training.weightUnit")
        let read = try object(await CoreCall.run("prefs.read", "{}"))
        XCTAssertEqual(read["goals.limit.period"] as? Int, 4)
        XCTAssertEqual(read["momentum.stepGoal"] as? Int, 12_000, "the image wins where it has a value")
        XCTAssertEqual(read["goals.introSeen"] as? Bool, true)
        XCTAssertNil(read["goals.limit.longTerm"], "a value Settings could never have written is dropped")
        XCTAssertEqual(read["training.weightUnit"] as? String, "pounds")
        let image = try await CoreGoalState.read(store: store) { _ in (GoalPrefs.periodLimit, GoalPrefs.longTermLimit) }
        XCTAssertEqual(image.0, 4)
        XCTAssertEqual(image.1, GoalPrefs.defaultLongTermLimit)
        // The goal keys left UserDefaults; the training key stays where its reader is.
        XCTAssertEqual(goalKeysInDefaults(), [])
        XCTAssertEqual(UserDefaults.standard.string(forKey: "training.weightUnit"), "pounds")

        // Idempotent: nothing left to adopt changes nothing, and a stale copy never overrides the image.
        let before = try await store.goalPreferenceState()
        await CorePrefs.adoptLegacyDefaults(into: store)
        let unchanged = try await store.goalPreferenceState()
        XCTAssertEqual(unchanged, before)
        UserDefaults.standard.set(11, forKey: "goals.limit.period")
        await CorePrefs.adoptLegacyDefaults(into: store)
        let kept = try await CoreGoalState.read(store: store) { _ in GoalPrefs.periodLimit }
        XCTAssertEqual(kept, 4)
        XCTAssertEqual(goalKeysInDefaults(), [])
    }

    func testReadRoundTripsEveryKeyFromTheStoredImage() async throws {
        let (_, path) = try openStore()
        let writes = [("goals.limit.longTerm", "7"), ("goals.limit.period", "8"), ("training.restWeekdays", "[1,7]"),
                      ("momentum.stepGoal", "10000"), ("goals.motivation.enabled", "false"),
                      ("goals.todayInviteDismissed", "true"), ("goals.introSeen", "true"),
                      ("training.weightUnit", #""pounds""#)]
        for (key, value) in writes {
            let ok = await CoreCall.run("prefs.write", #"{"key":"\#(key)","value":\#(value)}"#)
            XCTAssertEqual(ok, #"{"ok":true}"#, key)
        }
        let json = await CoreCall.run("prefs.read", "{}")
        // The JSON types Kotlin's `CorePrefs` reads them as (`optBoolean`, `optInt`, an array).
        XCTAssertTrue(json.contains(#""goals.motivation.enabled":false"#), json)
        XCTAssertTrue(json.contains(#""goals.introSeen":true"#), json)
        XCTAssertTrue(json.contains(#""goals.todayInviteDismissed":true"#), json)
        let read = try object(json)
        XCTAssertEqual(read["goals.limit.longTerm"] as? Int, 7)
        XCTAssertEqual(read["goals.limit.period"] as? Int, 8)
        XCTAssertEqual(read["training.restWeekdays"] as? [Int], [1, 7])
        XCTAssertEqual(read["momentum.stepGoal"] as? Int, 10_000)
        XCTAssertEqual(read["training.weightUnit"] as? String, "pounds")
        // Committed to SQLite: a store opened afresh on the same file holds them.
        let reopened = try await WhoopStore(path: path)
        let stored = try await CoreGoalState.preferences(store: reopened)
        XCTAssertEqual(stored.integer(forKey: "goals.limit.longTerm"), 7)
        XCTAssertEqual(stored.integer(forKey: "momentum.stepGoal"), 10_000)
        XCTAssertFalse(stored.bool(forKey: "goals.motivation.enabled"))
    }

    func testRefusesUnknownKeysAndOutOfRangeValues() async throws {
        let (store, _) = try openStore()
        let unknown = await CoreCall.run("prefs.write", #"{"key":"coach.apiKey","value":"x"}"#)
        XCTAssertEqual(unknown, #"{"ok":false}"#)
        let tooMany = await CoreCall.run("prefs.write", #"{"key":"goals.limit.longTerm","value":11}"#)
        XCTAssertEqual(tooMany, #"{"ok":false}"#)
        let unit = await CoreCall.run("prefs.write", #"{"key":"training.weightUnit","value":"stone"}"#)
        XCTAssertEqual(unit, #"{"ok":false}"#)
        let stored = try await CoreGoalState.preferences(store: store)
        XCTAssertNil(stored.object(forKey: "goals.limit.longTerm"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "goals.limit.longTerm"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "training.weightUnit"))
    }

    func testGoalKeysNeedAStoreAndOthersDoNot() async throws {
        let noGoal = await CorePrefs.write(key: "goals.limit.period", value: 5, store: nil)
        XCTAssertFalse(noGoal)
        XCTAssertNil(UserDefaults.standard.object(forKey: "goals.limit.period"))
        let unit = await CorePrefs.write(key: "training.weightUnit", value: "pounds", store: nil)
        XCTAssertTrue(unit)
        let read = await CorePrefs.read(store: nil)
        XCTAssertEqual(read["training.weightUnit"] as? String, "pounds")
        XCTAssertTrue(CorePrefs.goalKeys.isDisjoint(with: read.keys))
    }
}
