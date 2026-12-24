import XCTest
import StrandCore

/// What the Forge Today page reads again for each cause, and whether it first waits for a burst of changes to settle.
final class ForgeTodayReloadTests: XCTestCase {

    /// Coming back to the foreground waits exactly as a change of the page's data does, once the page has loaded.
    func testForegroundReturnWaitsLikeADataChange() {
        for loaded in [false, true] {
            XCTAssertEqual(ForgeTodayReload.wait(before: .returnedToForeground, loaded: loaded),
                           ForgeTodayReload.wait(before: .dataChanged, loaded: loaded))
        }
        XCTAssertEqual(ForgeTodayReload.wait(before: .returnedToForeground, loaded: true), .milliseconds(300))
    }

    /// The first load of the page does not wait: there is nothing on screen to keep.
    func testFirstLoadDoesNotWait() {
        XCTAssertNil(ForgeTodayReload.wait(before: .dataChanged, loaded: false))
        XCTAssertNil(ForgeTodayReload.wait(before: .returnedToForeground, loaded: false))
    }

    /// The coach's Momentum words change only the Momentum feed: the page lays them over the rows it already read
    /// instead of reading everything again, and without waiting.
    func testMomentumWordsRefreshOnlyTheFeed() {
        XCTAssertEqual(ForgeTodayReload.scope(for: .momentumWordsStored), .momentumFeed)
        XCTAssertNil(ForgeTodayReload.wait(before: .momentumWordsStored, loaded: true))
        XCTAssertEqual(ForgeTodayReload.scope(for: .dataChanged), .everything)
        XCTAssertEqual(ForgeTodayReload.scope(for: .returnedToForeground), .everything)
    }
}
