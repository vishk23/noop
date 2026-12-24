import XCTest
@testable import StrandAnalytics

/// Pins `VitalReadout`, the shared answers behind every nightly-vitals readout: which night a value belongs
/// to, the usual band around it, and the sentence over the vitals.
final class VitalReadoutTests: XCTestCase {

    // MARK: Recency

    func testTodayKeyIsLastNight() {
        XCTAssertEqual(VitalReadout.recency(day: "2026-12-06", todayKey: "2026-12-06"), .lastNight)
    }

    func testRowAfterTodayReadsAsLastNight() {
        XCTAssertEqual(VitalReadout.recency(day: "2026-12-07", todayKey: "2026-12-06"), .lastNight)
    }

    func testOlderNightInsideCarryIsEarlierWithItsDay() {
        let r = VitalReadout.recency(day: "2026-12-03", todayKey: "2026-12-06")
        XCTAssertEqual(r, .earlier(day: "2026-12-03"))
        XCTAssertTrue(r.showsValue)
    }

    /// The carry edge is the one `Baselines.freshestCarried` uses: seven days back is still shown, eight is not.
    func testCarryEdgeMatchesFreshestCarried() {
        let today = "2026-12-06"
        for day in ["2026-11-29", "2026-11-28"] {
            let carried = Baselines.freshestCarried([(day: day, value: 1.0)], todayKey: today) != nil
            XCTAssertEqual(VitalReadout.recency(day: day, todayKey: today).showsValue, carried, day)
        }
        XCTAssertEqual(VitalReadout.recency(day: "2026-11-28", todayKey: today), .stale(lastDay: "2026-11-28"))
    }

    func testNoDayIsNone() {
        XCTAssertEqual(VitalReadout.recency(day: nil, todayKey: "2026-12-06"), .none)
        XCTAssertEqual(VitalReadout.recency(day: "", todayKey: "2026-12-06"), .none)
        XCTAssertFalse(VitalReadout.Recency.none.showsValue)
    }

    func testYearBoundaryCarry() {
        XCTAssertEqual(VitalReadout.recency(day: "2026-12-30", todayKey: "2027-01-02"), .earlier(day: "2026-12-30"))
    }

    // MARK: Usual band

    private func trustedHistory(_ base: Double, jitter: Double, nights: Int = 30) -> [Double?] {
        (0..<nights).map { i in base + (i.isMultiple(of: 2) ? jitter : -jitter) }
    }

    /// The band and the verdict cannot disagree: across a sweep of values, a value inside low...high is
    /// exactly a value `VitalBands` calls in range.
    func testBandEdgesAgreeWithVerdictOnPersonalBasis() {
        let history = trustedHistory(55, jitter: 6)
        for v in stride(from: 10.0, through: 120.0, by: 0.5) {
            let band = VitalReadout.usualBand(value: v, history: history, populationRange: 40...120, cfg: Baselines.hrvCfg)
            XCTAssertEqual(band.result.basis, .personal)
            XCTAssertEqual(band.result, VitalBands.band(value: v, history: history, populationRange: 40...120,
                                                        cfg: Baselines.hrvCfg))
            XCTAssertEqual(band.isInside, (band.low...band.high).contains(v), "value \(v)")
        }
    }

    func testPersonalBandCarriesTheUsualAndOffset() {
        let band = VitalReadout.usualBand(value: 60, history: trustedHistory(55, jitter: 3),
                                          populationRange: 40...60, cfg: Baselines.restingHRCfg)
        let usual = try! XCTUnwrap(band.usual)
        XCTAssertTrue(band.low < usual && usual < band.high)
        XCTAssertEqual(band.offset(of: 60)!, 60 - usual, accuracy: 1e-9)
    }

    func testShortHistoryFallsBackToTypicalRange() {
        let band = VitalReadout.usualBand(value: 35, history: Array(repeating: 35.0, count: 5),
                                          populationRange: 40...120, cfg: Baselines.hrvCfg)
        XCTAssertEqual(band.result.basis, .population)
        XCTAssertNil(band.usual)
        XCTAssertNil(band.offset(of: 35))
        XCTAssertEqual(band.low, 40)
        XCTAssertEqual(band.high, 120)
        XCTAssertFalse(band.isInside)
    }

    func testPopulationOnlyVital() {
        let band = VitalReadout.usualBand(value: 97, history: [], populationRange: 95...100, cfg: nil)
        XCTAssertTrue(band.isInside)
        XCTAssertEqual(band.result.basis, .population)
        XCTAssertEqual(band.low, 95)
    }

    /// The keyed table is the explicit calls the iPhone made before it moved into the core, one per vital.
    func testKeyedBandMatchesEachVitalsOwnRangeAndConfig() {
        let h = trustedHistory(55, jitter: 4)
        XCTAssertEqual(VitalReadout.usualBand(key: "hrv", value: 52, history: h),
                       VitalReadout.usualBand(value: 52, history: h, populationRange: 40...120, cfg: Baselines.hrvCfg))
        XCTAssertEqual(VitalReadout.usualBand(key: "rhr", value: 58, history: h),
                       VitalReadout.usualBand(value: 58, history: h, populationRange: 40...60, cfg: Baselines.restingHRCfg))
        let resp = trustedHistory(15, jitter: 0.6)
        XCTAssertEqual(VitalReadout.usualBand(key: "resp", value: 15.4, history: resp),
                       VitalReadout.usualBand(value: 15.4, history: resp, populationRange: 12...20, cfg: Baselines.respCfg))
        // Blood oxygen is judged on the typical range only, whatever history comes with it.
        XCTAssertEqual(VitalReadout.usualBand(key: "spo2", value: 97, history: h),
                       VitalReadout.usualBand(value: 97, history: [], populationRange: 95...100, cfg: nil))
        XCTAssertNil(VitalReadout.usualBand(key: "steps", value: 9000, history: h))
    }

    func testKeyedSkinBandTellsAbsoluteFromDeviation() {
        let absolute = VitalReadout.usualBand(key: "skin", value: 34.6, history: [])
        XCTAssertEqual(absolute?.low, 33)
        XCTAssertEqual(absolute?.high, 36)
        let deviation = VitalReadout.usualBand(key: "skin", value: 0.2, history: [])
        XCTAssertEqual(deviation?.low, -0.6)
        XCTAssertEqual(deviation?.high, 0.6)
    }

    func testUsualPositionIsLinearInsideThePlacedBand() {
        let band = VitalReadout.UsualBand(result: .init(band: .inRange, basis: .personal, nights: 20),
                                          low: 40, high: 60, usual: 45)
        XCTAssertEqual(band.usualPosition(onTrack: 20...80)!, 35, accuracy: 1e-9)
        let typical = VitalReadout.UsualBand(result: .init(band: .inRange, basis: .population, nights: 0),
                                             low: 40, high: 60, usual: nil)
        XCTAssertNil(typical.usualPosition(onTrack: 20...80))
    }

    func testBandStaysInsidePhysiologicalBounds() {
        // A wide personal spread near the lower bound must not draw a band below what any body can reach.
        let history: [Double?] = (0..<30).map { i in i.isMultiple(of: 2) ? 8.0 : 30.0 }
        let band = VitalReadout.usualBand(value: 20, history: history, populationRange: 40...120, cfg: Baselines.hrvCfg)
        XCTAssertGreaterThanOrEqual(band.low, Baselines.hrvCfg.minVal)
    }

    // MARK: Headline

    private let personalIn = VitalBands.Result(band: .inRange, basis: .personal, nights: 20)
    private let personalOut = VitalBands.Result(band: .outOfRange, basis: .personal, nights: 20)
    private let typicalIn = VitalBands.Result(band: .inRange, basis: .population, nights: 3)
    private let empty = VitalBands.Result(band: .noData, basis: .population, nights: 0)

    func testHeadlineCountsScoredOnly() {
        XCTAssertEqual(VitalReadout.headline([personalIn, personalOut, typicalIn, empty]),
                       .counted(inRange: 2, of: 3))
    }

    func testHeadlineWithoutAnyBaseline() {
        XCTAssertEqual(VitalReadout.headline([typicalIn, typicalIn, empty]), .noUsualYet(scored: 2))
    }

    func testHeadlineWithNothing() {
        XCTAssertEqual(VitalReadout.headline([empty, empty]), .nothingScored)
        XCTAssertEqual(VitalReadout.headline([]), .nothingScored)
    }

    func testAllInsideUsual() {
        XCTAssertTrue(VitalReadout.allInsideUsual(.counted(inRange: 4, of: 4)))
        XCTAssertFalse(VitalReadout.allInsideUsual(.counted(inRange: 3, of: 4)))
        XCTAssertFalse(VitalReadout.allInsideUsual(.noUsualYet(scored: 4)))
        XCTAssertFalse(VitalReadout.allInsideUsual(.nothingScored))
    }
}
