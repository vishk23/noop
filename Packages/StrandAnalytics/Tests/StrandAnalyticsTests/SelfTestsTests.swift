import XCTest
@testable import StrandAnalytics

final class SelfTestsTests: XCTestCase {
    func testOnlyAgainstTheWearersOwnLastResult() {
        var r: [SelfTests.Result] = [.init(kind: .chairStand, day: "2026-10-01", value: 12)]
        XCTAssertEqual(SelfTests.latest(.chairStand, in: r)?.direction, .first)
        r.append(.init(kind: .chairStand, day: "2026-11-20", value: 13))
        XCTAssertEqual(SelfTests.latest(.chairStand, in: r)?.direction, .same)
        r.append(.init(kind: .chairStand, day: "2026-12-01", value: 16))
        XCTAssertEqual(SelfTests.latest(.chairStand, in: r)?.direction, .better)
        XCTAssertNil(SelfTests.latest(.pushUps, in: r))
    }

    func testTheWalkEndsAtSixMinutesWithItsMetres() {
        XCTAssertEqual(SelfTests.walkProgress(elapsedSeconds: 200, meters: 300), .secondsLeft(160))
        XCTAssertEqual(SelfTests.walkProgress(elapsedSeconds: 360, meters: 540), .done(540))
        XCTAssertEqual(SelfTests.walkProgress(elapsedSeconds: 360, meters: 10), .failed)
    }

    func testOfferedEverySixWeeksAndStoredOncePerDay() {
        let d = UserDefaults(suiteName: "SelfTestsTests")!
        d.removePersistentDomain(forName: "SelfTestsTests")
        SelfTests.record(.init(kind: .pushUps, day: "2026-12-01", value: 10), defaults: d)
        SelfTests.record(.init(kind: .pushUps, day: "2026-12-01", value: 12), defaults: d)
        XCTAssertEqual(SelfTests.stored(d).map(\.value), [12])
        XCTAssertFalse(SelfTests.shouldOffer(.pushUps, in: SelfTests.stored(d), on: "2026-12-20"))
        XCTAssertTrue(SelfTests.shouldOffer(.pushUps, in: SelfTests.stored(d), on: "2027-01-15"))
    }
}
