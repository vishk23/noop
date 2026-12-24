import XCTest
@testable import StrandAnalytics

final class HeartRateColorScaleTests: XCTestCase {
    private let zones = HRZones.zones(maxHR: 200)   // edges 100, 120, 140, 160, 180

    func testAnchorsStartAtRestThenZoneEdges() {
        XCTAssertEqual(HeartRateColorScale.anchors(zones: zones, restingHR: 55), [55, 100, 120, 140, 160, 180])
    }

    func testMissingOrTooHighRestStaysBelowZoneOne() {
        XCTAssertEqual(HeartRateColorScale.anchors(zones: zones, restingHR: nil).first, 85)
        XCTAssertEqual(HeartRateColorScale.anchors(zones: zones, restingHR: 0).first, 85)
        XCTAssertEqual(HeartRateColorScale.anchors(zones: zones, restingHR: 110).first, 99)
    }

    func testLevelInterpolatesAndClamps() {
        let a = HeartRateColorScale.anchors(zones: zones, restingHR: 60)
        XCTAssertEqual(HeartRateColorScale.level(bpm: 40, anchors: a), 0)
        XCTAssertEqual(HeartRateColorScale.level(bpm: 80, anchors: a), 0.5, accuracy: 1e-9)
        XCTAssertEqual(HeartRateColorScale.level(bpm: 130, anchors: a), 2.5, accuracy: 1e-9)
        XCTAssertEqual(HeartRateColorScale.level(bpm: 195, anchors: a), 5)
        XCTAssertEqual(HeartRateColorScale.level(bpm: 100, anchors: []), 0)
    }

    func testTheSameBpmReadsDifferentlyForDifferentMaxima() {
        let young = HeartRateColorScale.anchors(zones: HRZones.zones(maxHR: 200), restingHR: 50)
        let older = HeartRateColorScale.anchors(zones: HRZones.zones(maxHR: 150), restingHR: 70)
        XCTAssertLessThan(HeartRateColorScale.level(bpm: 120, anchors: young),
                          HeartRateColorScale.level(bpm: 120, anchors: older))
    }
}
