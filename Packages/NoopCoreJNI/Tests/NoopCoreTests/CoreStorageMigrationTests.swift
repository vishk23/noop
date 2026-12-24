import XCTest
@testable import WhoopStore
@testable import NoopCore

/// `storage.migration`: what Android's screen over the app reads while the store migrates.
final class CoreStorageMigrationTests: XCTestCase {
    func testALongRunIsShownWithItsPercentAndAFinishedOpenSettles() throws {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = 1_000_000
        p.currentWeight = 1_000_000
        p.startedAt = t0
        p.stepStartedAt = t0
        XCTAssertEqual(CoreStorage.migration(p, now: t0.addingTimeInterval(4)),
                       .init(showing: true, percent: 20, fraction: 0.2, settled: false))

        p.migrating = false
        p.settled = true
        p.doneWeight = 1_000_000
        p.currentWeight = 0
        p.stepStartedAt = nil
        XCTAssertEqual(CoreStorage.migration(p, now: t0.addingTimeInterval(60)),
                       .init(showing: false, percent: 100, fraction: 1, settled: true))
    }

    func testAShortRunIsNotShown() {
        var p = StoreMigrationProgress()
        p.migrating = true
        p.totalWeight = 3_000
        XCTAssertFalse(CoreStorage.migration(p, now: Date()).showing)
    }

    func testTheOpAnswersWithoutAStore() async throws {
        let answer = await CoreCall.run("storage.migration", "{}")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any])
        XCTAssertNotNil(json["showing"])
        XCTAssertNotNil(json["settled"])
    }
}
