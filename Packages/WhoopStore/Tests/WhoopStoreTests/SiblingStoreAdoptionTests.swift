import XCTest
import GRDB
@testable import WhoopStore

/// A store written by a sibling app of NOOP must open here with the data it keeps in tables of its own.
///
/// `sibling_v12_2_1_store.sql` is a `.dump` of a store written by that app's own WhoopStore (its 12.2.1): one scored
/// day, one imported journal answer, a food entry with its day-log row, two saved foods (one without a
/// serving weight), a day-log weight, a body-log weight and body fat, several day-log answers (one of them
/// derived from the journal, one water mirror) and one workout effort.
final class SiblingStoreAdoptionTests: XCTestCase {
    private let base = 1_780_000_000

    private func siblingStorePath() throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "sibling_v12_2_1_store", withExtension: "sql"))
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("sibling-\(UUID().uuidString).sqlite").path
        addTeardownBlock {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        }
        let queue = try DatabaseQueue(path: path)
        try queue.inDatabase { try $0.execute(sql: try String(contentsOf: url, encoding: .utf8)) }
        try queue.close()
        return path
    }

    func testASiblingStoreOpensWithItsSharedHistory() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let daily = try await store.dailyMetrics(deviceId: "my-whoop-noop", from: "2026-06-01", to: "2026-06-01")
        XCTAssertEqual(daily.first?.avgHrv, 48.5)
        let fromUpstream = try await store.openedFromUpstreamMigrations()
        XCTAssertTrue(fromUpstream, "the sibling store carries upstream's steps, so its scores are redone")
    }

    func testTheFoodLogArrivesWithItsDayAndTotals() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let entries = try await store.foodLogEntries(from: "2026-05-01", to: "2026-07-01")
        XCTAssertEqual(entries.count, 1)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.id, "sibling-food-1")
        XCTAssertEqual(entry.name, "Oatmeal")
        XCTAssertEqual(entry.day, "2026-06-02")
        XCTAssertEqual(entry.loggedAt, base + 400_000)
        XCTAssertEqual(entry.grams, 250)
        XCTAssertEqual(entry.portionLabel, "1 bowl")
        XCTAssertEqual(entry.origin, .online)
        XCTAssertEqual(entry.totals["energy_kcal"], 300)
        XCTAssertEqual(entry.totals["protein_g"], 10)
        XCTAssertNil(entry.totals["selenium_ug"], "a nutrient this fork does not track is left out")
        XCTAssertEqual(try XCTUnwrap(entry.per100g?["energy_kcal"]), 120, accuracy: 1e-9)

        let energyKey = try XCTUnwrap(WhoopStore.foodLogDayKeys.first { $0.nutrient == "energy_kcal" }?.key)
        let banked = try await store.syncRead { db in
            try Double.fetchOne(db, sql: "SELECT value FROM metricSeries WHERE deviceId = ? AND day = '2026-06-02' AND key = ?",
                                arguments: [WhoopStore.foodLogSourceId, energyKey])
        }
        XCTAssertEqual(banked, 300, "the day total is banked with the entry")
    }

    func testSavedFoodsNeedAServingWeight() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let foods = try await store.customFoods()
        XCTAssertEqual(foods.map(\.name), ["Greek yogurt"], "a food without a serving weight cannot be stored per 100 g")
        let yogurt = try XCTUnwrap(foods.first)
        XCTAssertEqual(yogurt.servingG, 200)
        XCTAssertEqual(yogurt.servingLabel, "1 cup")
        XCTAssertEqual(try XCTUnwrap(yogurt.per100g["protein_g"]), 10, accuracy: 1e-9)
        let favourites = try await store.foodFavourites()
        XCTAssertEqual(favourites.map(\.foodId), ["sibling-item-1"])
    }

    func testWeighInsComeFromBothLogs() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let rows = try await store.syncRead { db in
            try Row.fetchAll(db, sql: "SELECT takenAt, weightKg, deviceId FROM bodyWeightEntry ORDER BY takenAt")
        }
        XCTAssertEqual(rows.map { $0["weightKg"] as Double }, [82.5, 83.0])
        XCTAssertEqual(rows.map { $0["takenAt"] as Int }, [base + 500_000, base + 600_000])
        XCTAssertEqual(Set(rows.map { $0["deviceId"] as String }), [WhoopStore.noopWeightSourceId])
    }

    func testTheDayLogBecomesJournalAnswers() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let rows = try await store.syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM journal WHERE deviceId = 'noop-journal' ORDER BY question")
        }
        let byQuestion = Dictionary(uniqueKeysWithValues: rows.map { ($0["question"] as String, $0) })
        XCTAssertEqual(Set(byQuestion.keys), ["Alcohol", "Did you meditate?", "Did you use a sauna?"],
                       "water mirrors, weights, food and journal-derived rows are not answers")
        XCTAssertEqual(byQuestion["Alcohol"]?["numericValue"] as Double?, 2, "counts on one day are summed")
        XCTAssertEqual(byQuestion["Alcohol"]?["notes"] as String?, "wine")
        XCTAssertEqual(byQuestion["Did you use a sauna?"]?["answeredYes"] as Int?, 1)
        XCTAssertEqual(byQuestion["Did you use a sauna?"]?["day"] as String?, "2026-06-02")

        let imported = try await store.syncRead { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journal WHERE question = 'Did you feel stressed?'")
        }
        XCTAssertEqual(imported, 1, "the imported answer stays single")
    }

    func testWorkoutEffortBecomesASessionRating() async throws {
        let store = try await WhoopStore(path: try siblingStorePath())
        let ratings = try await store.trainingSessionRatings(from: base, to: base + 1_000_000)
        XCTAssertEqual(ratings.count, 1)
        XCTAssertEqual(ratings.first?.workoutStartTs, base + 300_000)
        XCTAssertEqual(ratings.first?.rpe, 7)
        XCTAssertEqual(ratings.first?.ratedAtTs, base + 304_000)
        XCTAssertEqual(ratings.first?.source, TrainingSessionRating.manualSource)
    }

    func testTheRecipeStartsOverAndTheCopyRunsOnce() async throws {
        let path = try siblingStorePath()
        let first = try await WhoopStore(path: path)
        let recipe = try await first.syncRead { db in
            try Int.fetchOne(db, sql: "SELECT value FROM cursors WHERE name = 'noopai:analysisRecipeVersion'")
        }
        XCTAssertEqual(recipe, 0)
        let again = try await first.adoptSiblingStoreDataIfNeeded()
        XCTAssertNil(again, "an adopted store is not copied twice")

        let reopened = try await WhoopStore(path: path)
        let entries = try await reopened.foodLogEntries(from: "2026-05-01", to: "2026-07-01")
        XCTAssertEqual(entries.count, 1)
        let answers = try await reopened.syncRead { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journal WHERE deviceId = 'noop-journal'")
        }
        XCTAssertEqual(answers, 3)
    }

    func testADayLogWeightInPoundsIsConverted() {
        XCTAssertEqual(SiblingStoreAdoption.weightKg(amount: 82.5, unit: "kg"), 82.5)
        XCTAssertEqual(SiblingStoreAdoption.weightKg(amount: 82.5, unit: nil), 82.5)
        XCTAssertEqual(try XCTUnwrap(SiblingStoreAdoption.weightKg(amount: 200, unit: "lb")), 90.718_474, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(SiblingStoreAdoption.weightKg(amount: 200, unit: " LBS ")), 90.718_474, accuracy: 1e-6)
        XCTAssertNil(SiblingStoreAdoption.weightKg(amount: 12, unit: "st"), "a unit it cannot read is not taken as kg")
        XCTAssertNil(SiblingStoreAdoption.weightKg(amount: .infinity, unit: "kg"))
    }

    func testServingsCountOnlyWhereTheLoggedEnergySaysSo() {
        // One serving's nutrients, two servings logged: the day log says 300 kcal.
        XCTAssertEqual(SiblingStoreAdoption.servingsFactor(storedKcal: 150, servings: 2, loggedKcal: 300), 2)
        // The nutrients are already the entry's totals.
        XCTAssertEqual(SiblingStoreAdoption.servingsFactor(storedKcal: 300, servings: 2, loggedKcal: 300), 1)
        // Nothing to tell by: taken as they stand.
        XCTAssertEqual(SiblingStoreAdoption.servingsFactor(storedKcal: 150, servings: 2, loggedKcal: nil), 1)
        XCTAssertEqual(SiblingStoreAdoption.servingsFactor(storedKcal: 150, servings: 1, loggedKcal: 300), 1)
    }

    func testRowsOfAnUnexpectedShapeAreSkippedNotTrapped() async throws {
        let path = try siblingStorePath()
        let queue = try DatabaseQueue(path: path)
        try queue.inDatabase { db in
            // A loose dump of another release: NOT NULL is not guaranteed there, so rebuild two tables without it.
            try db.execute(sql: """
                DROP TABLE bodyMeasurement;
                CREATE TABLE bodyMeasurement (id, deviceId, ts, kind, value, note);
                INSERT INTO bodyMeasurement VALUES (7, 'noop-log', 1780700000, 'weight', 84.0, NULL);
                INSERT INTO bodyMeasurement VALUES ('bm-null', 'noop-log', NULL, 'weight', 84.0, NULL);
                INSERT INTO bodyMeasurement VALUES ('bm-text', 'noop-log', 1780800000, 'weight', 'heavy', NULL);
                DROP TABLE workoutFeel;
                CREATE TABLE workoutFeel (deviceId, startTs, rating, ts);
                INSERT INTO workoutFeel VALUES ('noop-log', NULL, 7, 1780304000);
                INSERT INTO workoutFeel VALUES ('noop-log', 1780300000, 7, NULL);
                INSERT INTO logEntry VALUES ('weight-lb', 'noop-log', 'weight', '2026-06-20', 1782000000, NULL,
                                             200.0, 'lb', NULL, 'tap', NULL, 1782000000, NULL);
                """)
        }
        try queue.close()
        let store = try await WhoopStore(path: path)
        let rows = try await store.syncRead { db in
            try Row.fetchAll(db, sql: "SELECT id, weightKg FROM bodyWeightEntry ORDER BY takenAt")
        }
        let byId = Dictionary(uniqueKeysWithValues: rows.map { ($0["id"] as String, $0["weightKg"] as Double) })
        XCTAssertEqual(byId["sibling-7"], 84.0, "an integer id reads as its digits")
        XCTAssertNil(byId["sibling-bm-null"])
        XCTAssertNil(byId["sibling-bm-text"])
        XCTAssertEqual(try XCTUnwrap(byId["sibling-weight-lb"]), 90.718_474, accuracy: 1e-6)
        let ratings = try await store.trainingSessionRatings(from: base, to: base + 1_000_000)
        XCTAssertEqual(ratings.map(\.ratedAtTs), [base + 300_000], "a missing rating time falls back to the start")
    }

    func testAForkStoreIsLeftAlone() async throws {
        let store = try await WhoopStore.inMemory()
        let report = try await store.adoptSiblingStoreDataIfNeeded()
        XCTAssertNil(report)
    }
}
