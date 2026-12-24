import XCTest
@testable import WhoopProtocol

/// Event 29, STRAP_CONDITION_REPORT (#87). A synthetic frame built to the layout measured on a WHOOP 4.0
/// (firmware 41.17.6.0), with both checksums computed: body length 12 declared at @14, 4096 history pages
/// waiting (3.1 % of the flash), battery 81.2 %, charging, not worn, @24 = 11 as in every frame seen.
final class StrapConditionEventTests: XCTestCase {
    private let event29 = "aa1c00ab30011d0080e14e6800000c00001000001f002c030b01000099e67c59"
    /// The same frame declaring a body length of 0 at @14, checksums recomputed.
    private let declaresZero = "aa1c00ab30011d0080e14e6800000000001000001f002c030b010000b4778973"
    /// The same body under event number 0x011D (285), checksums recomputed.
    private let event285 = "aa1c00ab30011d0180e14e6800000c00001000001f002c030b0100000765a6c6"
    /// Declares 12 body bytes but carries 8, checksums recomputed.
    private let shortBody = "aa1800ff30011d0080e14e6800000c00001000001f002c03935ac81d"

    private func bytes(_ s: String) -> [UInt8] {
        stride(from: 0, to: s.count, by: 2).map {
            let i = s.index(s.startIndex, offsetBy: $0)
            return UInt8(s[i..<s.index(i, offsetBy: 2)], radix: 16)!
        }
    }

    func testEvent29DecodesItsBody() {
        let f = parseFrame(bytes(event29))
        XCTAssertTrue(f.ok, "the frame passes its checksums")
        let p = f.parsed
        XCTAssertEqual(p["event"]?.stringValue, "STRAP_CONDITION_REPORT(29)")
        XCTAssertEqual(p["pending_pages"]?.intValue, 4096)
        XCTAssertEqual(p["pending_permille"]?.intValue, 31)   // floor(4096 x 1000 / 131072)
        XCTAssertEqual(p["battery_pct"]?.doubleValue, 81.2)
        XCTAssertEqual(p["battery_charging"]?.intValue, 1)
        XCTAssertEqual(p["wrist_on"]?.intValue, 0)
    }

    func testTheFieldsRideTheStoredEventPayload() {
        let st = extractHistoricalStreams([parseFrame(bytes(event29))], deviceClockRef: 0, wallClockRef: 0)
        XCTAssertEqual(st.events.count, 1)
        let e = st.events[0]
        XCTAssertEqual(e.kind, "STRAP_CONDITION_REPORT(29)")
        XCTAssertEqual(e.payload["pending_pages"]?.intValue, 4096)
        XCTAssertEqual(e.payload["wrist_on"]?.intValue, 0)
        XCTAssertTrue(st.battery.isEmpty, "event 29 adds no battery row; BATTERY_LEVEL keeps that job")
        XCTAssertEqual(Set(e.payload.keys),
                       ["pending_pages", "pending_permille", "battery_pct", "battery_charging", "wrist_on"],
                       "only the decoded fields are stored, no inspection label")
    }

    func testABodyLengthOtherThan12DecodesNoField() {
        let f = parseFrame(bytes(declaresZero))
        XCTAssertTrue(f.ok, "the checksums are valid; only the declared length is wrong")
        for k in ["pending_pages", "pending_permille", "battery_pct", "battery_charging", "wrist_on"] {
            XCTAssertNil(f.parsed[k], k)
        }
    }

    func testAShortBodyDecodesNoField() {
        let f = parseFrame(bytes(shortBody))
        XCTAssertTrue(f.ok)
        XCTAssertEqual(f.parsed["event"]?.stringValue, "STRAP_CONDITION_REPORT(29)")
        for k in ["pending_pages", "pending_permille", "battery_pct", "battery_charging", "wrist_on"] {
            XCTAssertNil(f.parsed[k], k)
        }
    }

    func testAnEventNumberWhoseLowByteIs29DecodesNoField() {
        let f = parseFrame(bytes(event285))
        XCTAssertTrue(f.ok)
        for k in ["pending_pages", "pending_permille", "battery_pct", "battery_charging", "wrist_on"] {
            XCTAssertNil(f.parsed[k], k)
        }
    }
}
