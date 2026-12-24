import XCTest
@testable import Strand

final class HelpTipsWindowTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "HelpTipsWindowTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testTipsComeInTheFirstFourteenDaysOnly() {
        let defaults = freshDefaults()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(HelpTips.inboxTip(now: start, dayKey: "d0", defaults: defaults)?.kind, .helpTip)
        let day13 = start.addingTimeInterval(13 * 86_400)
        XCTAssertTrue(HelpTips.withinWindow(now: day13, defaults: defaults))
        let day14 = start.addingTimeInterval(14 * 86_400 + 1)
        XCTAssertFalse(HelpTips.withinWindow(now: day14, defaults: defaults))
        XCTAssertEqual(HelpTips.inboxTip(now: day14, dayKey: "d14", defaults: defaults)?.kind, .didYouKnow,
                       "after the window a weekly \"Did you know?\"")
    }

    func testTheWindowStartsOnTheFirstAskAndStaysThere() {
        let defaults = freshDefaults()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(HelpTips.withinWindow(now: start, defaults: defaults))
        // A later ask does not move the start.
        XCTAssertTrue(HelpTips.withinWindow(now: start.addingTimeInterval(10 * 86_400), defaults: defaults))
        XCTAssertFalse(HelpTips.withinWindow(now: start.addingTimeInterval(15 * 86_400), defaults: defaults))
    }
}
