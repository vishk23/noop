import XCTest
import StrandCore
import WhoopStore
@testable import NoopCore

/// The Android demo seed writes what the iPhone demo writes: four weeks of meals, and the journal reads meals and
/// workouts from the first open (owner's screen comparison 2026-12-09: Android's journal lacked them).
final class DemoJournalSourcesTests: XCTestCase {
    func testDemoJournalShowsMealsAndStrengthFromTheFirstOpen() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await DemoDataset.seedIfEmpty(store: store)
        _ = await FoodDemoSeed.seedIfEmpty(store: store, days: 28)
        _ = await JournalDemoSeed.seedIfEmpty(store: store)
        let reader = StoreReader(store: store, activeDeviceId: DemoDataset.deviceId,
                                 registeredWhoopIds: [DemoDataset.deviceId])
        await JournalSources.run(reader: reader)
        let today = StoreReader.localDayKey(Date())
        let page = await JournalBook.dayPage(reader: reader, day: today, today: today, languageTag: "en")
        let ids = Set(page.groups.flatMap(\.rows).map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["breakfast", "lunch", "dinner", "snacks"]), "\(ids.sorted())")
        XCTAssertTrue(ids.contains("strength_training"), "\(ids.sorted())")
    }
}
