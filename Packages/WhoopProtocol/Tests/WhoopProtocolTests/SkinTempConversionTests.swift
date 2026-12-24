import XCTest
@testable import WhoopProtocol

/// Device-family-aware skin-temp raw→°C conversion (#938).
///
/// The historical `skin_temp_raw` register is on DIFFERENT scales per family: CENTIDEGREES on the 5/MG v18
/// (@73) and DECIDEGREES on the WHOOP 4.0 v24 (@76). The 4.0 path used to read @72, which is not a
/// temperature, through a per-device anchor; these tests pin the decidegree scale and the band that keeps
/// any @72 count banked before the change out of the computation.
final class SkinTempConversionTests: XCTestCase {

    // MARK: - WHOOP 5/MG (unchanged: raw/100 centidegrees)

    /// The proven 5/MG scale: the real Whoop5HistoricalTests captures read worn 3057 = 30.6 °C and
    /// off-wrist 2247 = 22.5 °C — physically right on both ends. This must NOT change.
    func testWhoop5IsUnchangedCentidegrees() {
        XCTAssertEqual(skinTempCelsius(raw: 3057, family: .whoop5), 30.57, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 2247, family: .whoop5), 22.47, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 3400, family: .whoop5), 34.0, accuracy: 1e-9)
    }

    // MARK: - WHOOP 4.0 v24 (@76, decidegrees)

    /// raw/10, independent of any anchor.
    func testWhoop4IsDecidegrees() {
        XCTAssertEqual(skinTempCelsius(raw: 297, family: .whoop4), 29.7, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 335, family: .whoop4), 33.5, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 230, family: .whoop4), 23.0, accuracy: 1e-9)
    }

    /// Worn overnight values (one wearer: 33.5–34.3 °C) clear the 28–42 °C worn gate; an off-wrist room
    /// value (~23 °C) does not.
    func testWhoop4WornValuesClearTheWornGateAndRoomDoesNot() {
        for raw in [325, 335, 338, 343, 344] {
            let c = skinTempCelsius(raw: raw, family: .whoop4)
            XCTAssertGreaterThanOrEqual(c, 28.0, "worn 4.0 raw \(raw) → \(c) °C")
            XCTAssertLessThanOrEqual(c, 42.0, "worn 4.0 raw \(raw) → \(c) °C")
        }
        XCTAssertLessThan(skinTempCelsius(raw: 230, family: .whoop4), 28.0)
    }

    /// `anchorRaw` no longer moves a 4.0 reading (it never moved a 5/MG one).
    func testWhoop4IgnoresAnchor() {
        XCTAssertEqual(skinTempCelsius(raw: 335, family: .whoop4, anchorRaw: 826.0), 33.5, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 335, family: .whoop4, anchorRaw: 1290.0), 33.5, accuracy: 1e-9)
        XCTAssertEqual(skinTempCelsius(raw: 335, family: .whoop4),
                       skinTempCelsius(raw: 335, family: .whoop4, anchorRaw: Whoop4SkinTemp.anchorRaw), accuracy: 1e-12)
        XCTAssertEqual(skinTempCelsius(raw: Int(Whoop4SkinTemp.anchorRaw), family: .whoop4),
                       Whoop4SkinTemp.anchorCelsius, accuracy: 1e-9)
    }

    /// The two scales differ for the same register value.
    func testWhoop4AndWhoop5DifferForTheSameRaw() {
        XCTAssertNotEqual(skinTempCelsius(raw: 335, family: .whoop4),
                          skinTempCelsius(raw: 335, family: .whoop5), accuracy: 1e-6)
    }

    // MARK: - plausible band (keeps old @72 counts out)

    /// The band is 20.0–45.0 °C in decidegrees.
    func testWhoop4BandBounds() {
        XCTAssertEqual(Whoop4SkinTemp.wornMinRaw, 200)
        XCTAssertEqual(Whoop4SkinTemp.wornMaxRaw, 450)
    }

    /// Every @72 count a store may hold from before the change — the no-contact floor (~506–520), the two
    /// reported worn bands (~760–865 and ~1100–1600) and the 2047 saturation — lies above the band, so it can
    /// neither enter a nightly mean nor the median.
    func testOldFrame72CountsAreOutsideTheBand() {
        for raw in [506, 509, 520, 760, 826, 865, 900, 1100, 1290, 1600, 2040, 2047] {
            XCTAssertGreaterThan(raw, Whoop4SkinTemp.wornMaxRaw, "old @72 count \(raw) must fall outside the band")
        }
        let old = Array(repeating: 826, count: 200) + Array(repeating: 1290, count: 200)
        XCTAssertNil(Whoop4SkinTemp.deviceAnchorRaw(old))
    }

    // MARK: - deviceAnchorRaw (now a diagnostic: the device's worn median ×10)

    /// Odd count: the middle in-band raw.
    func testDeviceAnchorRawIsMedianOfInBandRaws() throws {
        let raws = Array(290...390) // 101 in-band values, median 340
        XCTAssertEqual(raws.count, 101)
        XCTAssertEqual(try XCTUnwrap(Whoop4SkinTemp.deviceAnchorRaw(raws)), 340.0, accuracy: 1e-9)
    }

    /// Out-of-band raws (old @72 counts, implausible lows) never enter the median.
    func testDeviceAnchorRawExcludesOutOfBand() throws {
        let worn = Array(repeating: 338, count: 100)
        let contaminated = worn + Array(repeating: 150, count: 40) + Array(repeating: 826, count: 40)
            + Array(repeating: 2047, count: 40)
        XCTAssertEqual(try XCTUnwrap(Whoop4SkinTemp.deviceAnchorRaw(contaminated)), 338.0, accuracy: 1e-9)
    }

    /// Fewer than `minAnchorSamples` in-band raws → nil.
    func testDeviceAnchorRawNilBelowMinSamples() throws {
        XCTAssertEqual(Whoop4SkinTemp.minAnchorSamples, 100)
        XCTAssertNil(Whoop4SkinTemp.deviceAnchorRaw(Array(repeating: 338, count: 99)))
        XCTAssertEqual(try XCTUnwrap(Whoop4SkinTemp.deviceAnchorRaw(Array(repeating: 338, count: 100))),
                       338.0, accuracy: 1e-9)
    }

    /// Even count: the two middle in-band raws are averaged.
    func testDeviceAnchorRawEvenCountAveragesMiddleTwo() throws {
        let raws = Array(301...400) // 100 values, middle two are 350 and 351
        XCTAssertEqual(try XCTUnwrap(Whoop4SkinTemp.deviceAnchorRaw(raws)), 350.5, accuracy: 1e-9)
    }
}
