import XCTest
@testable import StrandCore
import WhoopStore

/// Logging a cart is one sequence in the core (`FoodCartLog`), run by the iOS add sheet and by Android through
/// `food.logCart`, so the two phones store the same entry for the same cart (code-health 2026-12-08, item 7).
final class FoodCartLogTests: XCTestCase {
    private let at = Date(timeIntervalSince1970: 1_762_600_000)
    private let oats = FoodItem(id: "bls:C133000", source: .bls, name: "Haferflocken",
                                per100g: NutrientAmounts([.energyKcal: 370, .proteinG: 13]))
    private let porridge = FoodItem(id: "recipe:abc", source: .recipe, name: "Porridge",
                                    per100g: NutrientAmounts([.energyKcal: 120]))
    private let found = FoodItem(id: "off:4000000000001", source: .online, name: "EIWEISS BROT",
                                 per100g: NutrientAmounts([.energyKcal: 260, .proteinG: 24]), barcode: "4000000000001",
                                 ingredients: "Weizeneiweiß, Sojaschrot")

    // MARK: The origin rule

    func testACartWithARecipeIsStoredAsRecipe() async throws {
        let store = try await WhoopStore.inMemory()
        let logged = await FoodCartLog.log([.init(item: oats, grams: 50), .init(item: porridge, grams: 300)],
                                           at: at, meal: .breakfast, store: store)
        XCTAssertEqual(logged?.entries.map(\.origin), [.recipe, .recipe])
        XCTAssertEqual(logged?.entries.last?.recipeId, "abc")
    }

    func testACartFromTheSearchIsStoredAsSearch() async throws {
        let store = try await WhoopStore.inMemory()
        let logged = await FoodCartLog.log([.init(item: oats, grams: 50)], at: at, meal: nil, store: store)
        XCTAssertEqual(logged?.entries.map(\.origin), [.search])
    }

    func testTheOriginRuleReadsTheItemsAsLogged() {
        XCTAssertEqual(FoodCartLog.origin(of: [oats, porridge]), .recipe)
        XCTAssertEqual(FoodCartLog.origin(of: [oats, found]), .search)
        XCTAssertEqual(FoodCartLog.origin(of: []), .search)
    }

    // MARK: The meal photo

    func testThePhotoOfALineIsKeptOnItsEntry() async throws {
        let store = try await WhoopStore.inMemory()
        let logged = await FoodCartLog.log([.init(item: oats, grams: 50, portionLabel: "1 bowl", photoId: "p1"),
                                            .init(item: porridge, grams: 300)],
                                           at: at, meal: .breakfast, store: store)
        XCTAssertEqual(logged?.entries.map(\.photoId), ["p1", nil])
        XCTAssertEqual(logged?.entries.first?.portionLabel, "1 bowl")
        let stored = try await store.foodLogEntries(from: "0000-00-00", to: "9999-99-99")
        XCTAssertEqual(Set(stored.compactMap(\.photoId)), ["p1"], "the photo id reaches the store, not only the reply")
    }

    // MARK: Online results kept as the wearer's own

    func testAnOnlineResultIsKeptAsTheWearersOwnFoodAndLoggedUnderIt() async throws {
        let store = try await WhoopStore.inMemory()
        let result = await FoodCartLog.log([.init(item: found, grams: 60)], at: at, meal: nil, store: store)
        let logged = try XCTUnwrap(result)
        let own = try await store.customFoods()
        XCTAssertEqual(own.count, 1)
        XCTAssertEqual(own.first?.origin, .online)
        XCTAssertEqual(own.first?.sourceId, found.id)
        XCTAssertEqual(logged.entries.first?.foodId, own.first?.id, "the entry names the kept copy, not the online row")
        XCTAssertEqual(logged.kept.first?.source, .own)
        XCTAssertEqual(logged.originals, [found], "the found product, with its ingredients, for the coach")
    }

    func testTheSameOnlineResultLoggedTwiceIsKeptOnce() async throws {
        let store = try await WhoopStore.inMemory()
        let first = await FoodCartLog.log([.init(item: found, grams: 60)], at: at, meal: nil, store: store)
        let second = await FoodCartLog.log([.init(item: found, grams: 30)], at: at.addingTimeInterval(3_600),
                                           meal: nil, store: store)
        let own = try await store.customFoods()
        XCTAssertEqual(own.count, 1, "a second log of the same product does not keep a second copy")
        XCTAssertEqual(first?.entries.first?.foodId, second?.entries.first?.foodId)
    }

    // MARK: The coach's part

    func testTheCoachFillsGapsBeforeTheSaveAndClassifiesAfterIt() async throws {
        let store = try await WhoopStore.inMemory()
        let seen = Recorder()
        let coach = FoodCartLog.Coach(
            fillGaps: { items in
                await seen.note("fill \(items.map(\.source.rawValue).joined(separator: ","))")
                return items.map { var item = $0; item.per100g[.ironMg] = 2; item.estimatedKeys = ["iron_mg"]; return item }
            },
            classify: { kept, originals in
                await seen.note("classify \(kept.count) \(originals.first?.ingredients ?? "-")")
                return kept.count
            })
        let result = await FoodCartLog.log([.init(item: found, grams: 100)], at: at, meal: nil, store: store, coach: coach)
        let logged = try XCTUnwrap(result)
        XCTAssertEqual(logged.entries.first?.totals["iron_mg"], 2, "filled values are in the stored totals")
        XCTAssertEqual(logged.entries.first?.estimatedKeys, ["iron_mg"])
        let classified = await logged.classifying?.value
        XCTAssertEqual(classified, 1)
        let notes = await seen.notes
        XCTAssertEqual(notes, ["fill own", "classify 1 Weizeneiweiß, Sojaschrot"],
                       "gaps are filled on the kept copy; the classification reads the found ingredients")
    }

    func testWithoutGapFillingTheCoachOnlyClassifies() async throws {
        let store = try await WhoopStore.inMemory()
        let seen = Recorder()
        let coach = FoodCartLog.Coach(fillGaps: nil, classify: { kept, _ in await seen.note("classify"); return kept.count })
        let result = await FoodCartLog.log([.init(item: oats, grams: 50)], at: at, meal: nil, store: store, coach: coach)
        let logged = try XCTUnwrap(result)
        _ = await logged.classifying?.value
        let notes = await seen.notes
        XCTAssertEqual(notes, ["classify"])
    }

    func testWithoutACoachNothingIsClassified() async throws {
        let store = try await WhoopStore.inMemory()
        let logged = await FoodCartLog.log([.init(item: oats, grams: 50)], at: at, meal: nil, store: store)
        XCTAssertNotNil(logged)
        XCTAssertNil(logged?.classifying)
    }

    // MARK: Refusals

    func testAnEmptyCartLogsNothing() async throws {
        let store = try await WhoopStore.inMemory()
        let logged = await FoodCartLog.log([], at: at, meal: nil, store: store)
        XCTAssertNil(logged)
    }
}

private actor Recorder {
    private(set) var notes: [String] = []
    func note(_ text: String) { notes.append(text) }
}
