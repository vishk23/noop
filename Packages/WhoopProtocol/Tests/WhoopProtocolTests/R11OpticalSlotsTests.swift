import XCTest
@testable import WhoopProtocol

/// WHOOP 4.0 R11 (#87): four slots at @17 + 425k, each a 25-byte descriptor and two lanes of 50 signed 24-bit
/// samples (lane A at slot + 25, lane B at slot + 225) in 4-byte containers. Frames are synthetic, built to
/// the layout measured on one strap (41.17.6.0), with both checksums computed.
final class R11OpticalSlotsTests: XCTestCase {

    /// A 1932-byte R11 frame. `lane(slot, lane, i)` gives sample i (0..<50) of lane 0 (A) or 1 (B) of slot 1...4.
    private func r11Frame(subtype: UInt8 = 11, _ lane: (Int, Int, Int) -> Int) -> [UInt8] {
        var inner = [UInt8](repeating: 0, count: 1924)
        inner[0] = 0x2B
        inner[1] = subtype
        for (i, b) in [UInt8(0x10), 0x27, 0, 0].enumerated() { inner[3 + i] = b }        // frame counter
        for (i, b) in [UInt8(0x80), 0xE1, 0x4E, 0x68].enumerated() { inner[7 + i] = b }  // unix 1,750,000,000
        for k in 0..<4 {
            let slot = 13 + k * 425
            for d in 0..<25 { inner[slot + d] = UInt8((k * 25 + d) & 0xFF) }          // descriptor bytes
            for l in 0..<2 {
                for i in 0..<50 {
                    let v = lane(k + 1, l, i)
                    let u = UInt32(bitPattern: Int32(v))                                // sign-extended container
                    let off = slot + 25 + l * 200 + i * 4
                    for b in 0..<4 { inner[off + b] = UInt8((u >> (8 * UInt32(b))) & 0xFF) }
                }
            }
        }
        inner[13 + 1700 + 2] = 1                                                          // trailer as seen
        let declared = inner.count + 4
        var frame: [UInt8] = [0xAA, UInt8(declared & 0xFF), UInt8(declared >> 8)]
        frame.append(crc8(frame, 1, 3))
        frame += inner
        let c = crc32(inner)
        for b in 0..<4 { frame.append(UInt8((c >> (8 * UInt32(b))) & 0xFF)) }
        return frame
    }

    func testSlotsOneAndFourActiveAsInMostFrames() {
        let f = parseFrame(r11Frame { slot, lane, i in
            switch slot {
            case 1: return lane == 0 ? 200_000 + i : 250_000 - i
            case 4: return lane == 0 ? -1_000 - i : 9_500        // a negative lane: the top byte is 0xFF
            default: return 0
            }
        })
        XCTAssertTrue(f.ok, "checksums are valid")
        XCTAssertEqual(f.parsed["r11_active_slots"], .intArray([1, 4]))
        XCTAssertEqual(f.parsed["r11_slot1_a_mean"]?.doubleValue, 200_024.5)
        XCTAssertEqual(f.parsed["r11_slot1_b_mean"]?.doubleValue, 249_975.5)
        XCTAssertEqual(f.parsed["r11_slot4_a_mean"]?.doubleValue, -1_024.5)
        XCTAssertEqual(f.parsed["r11_slot4_b_mean"]?.intValue, 9_500)
        XCTAssertEqual(f.parsed["r11_slot2_a_mean"]?.intValue, 0)
        XCTAssertEqual(f.parsed["ppg_mean"]?.doubleValue, 200_024.5, "ppg_mean is slot 1 lane A")
        XCTAssertEqual(f.parsed["ppg_sample_count"]?.intValue, 50)
        XCTAssertEqual(f.parsed["r11_slot4_desc"]?.stringValue,
                       (75..<100).map { String(format: "%02x", $0) }.joined())
    }

    func testAllFourSlotsActive() {
        let f = parseFrame(r11Frame { slot, lane, i in slot * 1_000 + lane * 100 + i })
        XCTAssertTrue(f.ok)
        XCTAssertEqual(f.parsed["r11_active_slots"], .intArray([1, 2, 3, 4]))
        XCTAssertEqual(f.parsed["r11_slot3_b_mean"]?.doubleValue, 3_124.5)
    }

    /// The old reading took 419 samples from @42 straight through every slot; each lane is now 50 samples
    /// and stops before the next descriptor.
    func testALaneDoesNotRunIntoTheNextDescriptor() {
        let f = parseFrame(r11Frame { slot, lane, _ in slot == 1 && lane == 1 ? 7 : 0 })
        XCTAssertEqual(f.parsed["r11_slot1_b_mean"]?.intValue, 7)
        XCTAssertEqual(f.parsed["r11_slot2_a_mean"]?.intValue, 0)
        XCTAssertEqual(f.parsed["r11_active_slots"], .intArray([1]))
    }

    /// Every R11 frame seen carries subtype 11 at @5; a 1921-byte payload under another subtype is not read as slots.
    func testAnotherSubtypeIsNotReadAsSlots() {
        let f = parseFrame(r11Frame(subtype: 6) { slot, _, i in slot * 1_000 + i })
        XCTAssertTrue(f.ok)
        XCTAssertNil(f.parsed["r11_active_slots"])
        XCTAssertNil(f.parsed["ppg_mean"])
    }
}
