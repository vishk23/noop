import Foundation
import XCTest
import StrandCore
import WhoopStore
@testable import NoopCore

/// Android logs a cart through `food.logCart` (and `coach.foodLogCart` with the coach on), iOS through
/// `FoodCartLog.log` directly. Both must store the same entry for the same cart: before 2026-12-08 Android stored a
/// recipe cart as `search` and dropped the meal photo (code-health 2026-12-08, item 7).
@MainActor
final class CoreFoodLogCartTests: XCTestCase {
    private let at = Date(timeIntervalSince1970: 1_762_600_000)
    private let oats = FoodItem(id: "bls:C133000", source: .bls, name: "Haferflocken",
                                per100g: NutrientAmounts([.energyKcal: 370, .proteinG: 13]))
    private let porridge = FoodItem(id: "recipe:abc", source: .recipe, name: "Porridge",
                                    per100g: NutrientAmounts([.energyKcal: 120]))
    private let found = FoodItem(id: "off:4000000000001", source: .online, name: "EIWEISS BROT",
                                 per100g: NutrientAmounts([.energyKcal: 260, .proteinG: 24]), barcode: "4000000000001")

    /// A cart line as Kotlin's `CoreFood.logCart` sends it.
    private func wire(_ item: FoodItem, grams: Double, portionLabel: String? = nil, photoId: String? = nil) throws -> [String: Any] {
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        var line: [String: Any] = ["item": json, "grams": grams]
        if let portionLabel { line["portionLabel"] = portionLabel }
        if let photoId { line["photoId"] = photoId }
        return line
    }

    private func entries(_ answer: String) throws -> [[String: Any]] {
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any], answer)
        return try XCTUnwrap(object["entries"] as? [[String: Any]], answer)
    }

    func testARecipeCartThroughTheOpIsStoredAsRecipe() async throws {
        let store = try await WhoopStore.inMemory()
        // Kotlin sent `origin: search` for every cart; the rule is the core's now, whatever the caller says.
        let answer = await CoreFood.run("food.logCart", args: [
            "items": [try wire(oats, grams: 50), try wire(porridge, grams: 300)],
            "at": at.timeIntervalSince1970, "origin": "search", "meal": "breakfast"], store: store)
        XCTAssertEqual(try entries(answer).map { $0["origin"] as? String }, ["recipe", "recipe"])
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(Set(stored.map(\.origin)), [.recipe])
    }

    func testThePhotoIdOfALineReachesTheStore() async throws {
        let store = try await WhoopStore.inMemory()
        let answer = await CoreFood.run("food.logCart", args: [
            "items": [try wire(oats, grams: 50, photoId: "p1")], "at": at.timeIntervalSince1970], store: store)
        XCTAssertEqual(try entries(answer).first?["photoId"] as? String, "p1")
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(stored.map(\.photoId), ["p1"])
    }

    func testAnOnlineResultThroughTheOpIsKeptOnceAsTheWearersOwn() async throws {
        let store = try await WhoopStore.inMemory()
        for grams in [60.0, 30.0] {
            _ = await CoreFood.run("food.logCart", args: [
                "items": [try wire(found, grams: grams)], "at": at.timeIntervalSince1970], store: store)
        }
        let own = try await store.customFoods()
        XCTAssertEqual(own.map(\.sourceId), [found.id])
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(Set(stored.compactMap(\.foodId)), Set(own.map(\.id)))
    }

    func testALineThatDoesNotReadRefusesTheWholeCart() async throws {
        let store = try await WhoopStore.inMemory()
        let answer = await CoreFood.run("food.logCart", args: [
            "items": [try wire(oats, grams: 50), ["item": ["id": "x"], "grams": 10]], "at": at.timeIntervalSince1970],
                                        store: store)
        XCTAssertEqual(answer, #"{"error":"invalid"}"#)
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertTrue(stored.isEmpty)
    }

    /// The same cart through each platform's door stores the same rows, apart from the fresh ids and stamps.
    func testBothPlatformEntryPointsStoreTheSameEntries() async throws {
        func comparable(_ entries: [FoodLogEntry]) -> [String] {
            entries.sorted { $0.name < $1.name }.map { e in
                let food = e.foodId.map { $0.hasPrefix("own:") ? "own" : $0 } ?? "-"
                return [e.name, food, e.day, "\(e.loggedAt)", e.meal ?? "-", "\(e.grams ?? -1)", e.portionLabel ?? "-",
                        e.origin.rawValue, e.recipeId ?? "-", e.photoId ?? "-",
                        e.totals.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")]
                    .joined(separator: "|")
            }
        }
        let iosStore = try await WhoopStore.inMemory()
        let lines: [FoodCartLog.Line] = [.init(item: oats, grams: 50, portionLabel: "1 bowl", photoId: "p1"),
                                         .init(item: porridge, grams: 300, photoId: "p1"),
                                         .init(item: found, grams: 60, photoId: "p1")]
        _ = await FoodCartLog.log(lines, at: at, meal: .breakfast, store: iosStore)

        let androidStore = try await WhoopStore.inMemory()
        _ = await CoreFood.run("food.logCart", args: [
            "items": try lines.map { try wire($0.item, grams: $0.grams, portionLabel: $0.portionLabel, photoId: $0.photoId) },
            "at": at.timeIntervalSince1970, "meal": "breakfast"], store: androidStore)

        let ios = try await iosStore.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        let android = try await androidStore.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(ios.count, 3)
        XCTAssertEqual(comparable(android), comparable(ios))
    }

    /// With the coach on, Android's door is `coach.foodLogCart`: the same function, with the coach's part.
    func testTheCoachDoorStoresTheSameEntries() async throws {
        CoreCoach.resetForTesting()
        defer { CoreCoach.resetForTesting() }
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let answer = await CoreCoach.run("coach.foodLogCart", args: [
            "items": [try wire(porridge, grams: 300, photoId: "p1")], "at": at.timeIntervalSince1970,
            "meal": "dinner", "fillGaps": false], reader: reader)
        let wired = try entries(answer)
        XCTAssertEqual(wired.map { $0["origin"] as? String }, ["recipe"])
        XCTAssertEqual(wired.map { $0["photoId"] as? String }, ["p1"])
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(stored.map(\.meal), ["dinner"])
    }
}
