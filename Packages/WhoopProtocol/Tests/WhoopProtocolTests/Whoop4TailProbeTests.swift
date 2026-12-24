import XCTest
@testable import WhoopProtocol

/// The WHOOP 4.0 v24 record tail (#2945): `spo2_candidate_86` is banked only when nonzero, and every v24 record
/// feeds the per-offload log probe. (`@80` keeps its stored raw row; staging ignores it, see `OuraRespScale`.)
final class Whoop4TailProbeTests: XCTestCase {

    /// The same real on-wrist v24 record `Whoop4HistoricalV24HardwareTests` pins (HR 109, daytime): @35 = 255,
    /// @80 = 3073, @86 = 0, @92 = 708.
    private let realV24Hex =
        "aa6400a12f18054c1c0a023ed0266a5037805418016d022b0234020000000000006b07ff00" +
        "85593c1f65cebed7b3e63eb85a5f3f000080401f65cebed7b3e63eb85a5f3f500264025d03" +
        "640229014009010c020c00000000000f0001c4020000000000008fdeb278"

    private func frame(spo2: UInt8? = nil) -> [UInt8] {
        var f = [UInt8](); var i = realV24Hex.startIndex
        while i < realV24Hex.endIndex {
            let j = realV24Hex.index(i, offsetBy: 2)
            f.append(UInt8(realV24Hex[i..<j], radix: 16)!); i = j
        }
        if let spo2 {
            f[86] = spo2
            let length = Int(f[1]) | Int(f[2]) << 8
            let crc = crc32(f, 4, length)
            for k in 0..<4 { f[length + k] = UInt8((crc >> (8 * UInt32(k))) & 0xFF) }
        }
        return f
    }

    func testRealRecordDecodesTheTail() {
        let out = parseFrame(frame())
        XCTAssertEqual(out.parsed["beat_confidence"]?.intValue, 255)
        XCTAssertEqual(out.parsed["spo2_candidate_86"]?.intValue, 0)
        XCTAssertEqual(out.parsed["step_counter_92"]?.intValue, 708)

        let st = extractHistoricalStreams([out], deviceClockRef: 0, wallClockRef: 0)
        XCTAssertTrue(st.v18Aux.isEmpty, "a 0 candidate byte (outside a window) banks nothing")
        XCTAssertEqual(st.whoop4Tail.records, 1)
        XCTAssertEqual(st.whoop4Tail.confidenceTop, 1)
        XCTAssertEqual(st.whoop4Tail.counterFirst, 708)
    }

    func testInWindowCandidateRidesTheAuxSlot() {
        let out = parseFrame(frame(spo2: 95))
        XCTAssertEqual(out.crcOK, true)
        let st = extractHistoricalStreams([out], deviceClockRef: 0, wallClockRef: 0)
        XCTAssertEqual(st.v18Aux, [V18AuxSample(ts: 1_780_928_574, auxByte82: 95)])
        XCTAssertEqual(st.whoop4Tail.spo2Values, 1)
        XCTAssertEqual(st.whoop4Tail.spo2Windows, 1)
    }

    func testProbeCountsWindowsConfidenceAndRmssd() {
        var p = Whoop4TailProbe()
        p.add(ts: 0, confidence: 255, rr: [1000], spo2Candidate: 0, counter: 100)
        p.add(ts: 1, confidence: 255, rr: [1010], spo2Candidate: 96, counter: 101)
        p.add(ts: 2, confidence: 100, rr: [1400], spo2Candidate: 97, counter: 103)
        p.add(ts: 1_200, confidence: 200, rr: [1020], spo2Candidate: 94, counter: 150)
        XCTAssertEqual(p.records, 4)
        XCTAssertEqual([p.confidenceLow, p.confidenceMid, p.confidenceTop], [1, 1, 2])
        XCTAssertEqual(p.spo2Windows, 2)
        XCTAssertEqual(p.spo2Min, 94); XCTAssertEqual(p.spo2Max, 97)
        // all pairs: 10, 390, -380; top-only: just 10
        XCTAssertEqual(p.rmssdTop!, 10, accuracy: 1e-9)
        XCTAssertEqual(p.rmssdAll!, ((100.0 + 152_100 + 144_400) / 3).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(p.counterDrops, 0)
        XCTAssertEqual(p.logLine?.hasPrefix("WHOOP 4.0 tail probe (#2945): records=4"), true)
    }

    func testMergeKeepsAStraddlingWindowAsOneAndSeesACounterDrop() {
        var a = Whoop4TailProbe(), b = Whoop4TailProbe()
        a.add(ts: 0, confidence: 255, rr: [], spo2Candidate: 95, counter: 500)
        b.add(ts: 30, confidence: 255, rr: [], spo2Candidate: 96, counter: 400)
        a.merge(b)
        XCTAssertEqual(a.records, 2)
        XCTAssertEqual(a.spo2Windows, 1)
        XCTAssertEqual(a.counterDrops, 1)
        XCTAssertEqual(a.counterFirst, 500); XCTAssertEqual(a.counterLast, 400)
        XCTAssertNil(Whoop4TailProbe().logLine)
    }

    /// The real record's `@84` byte reaches the probe through the decoder, not only through `add`.
    func testRealRecordFeedsTheFlagByte() {
        let out = parseFrame(frame())
        let byte = out.parsed["sleep_state_byte"]?.intValue
        XCTAssertNotNil(byte)
        let st = extractHistoricalStreams([out], deviceClockRef: 0, wallClockRef: 0)
        XCTAssertEqual(st.whoop4Tail.flagBytes, [byte!: 1])
    }

    /// A worn strap banks a record a second; an unworn one every ~30 s. The line has to tell them apart.
    func testCoverageSeparatesDenseFromSparse() {
        var dense = Whoop4TailProbe()
        for t in 0..<600 { dense.add(ts: t, confidence: 255, rr: [], spo2Candidate: 0, counter: nil, flagByte: 0x20) }
        XCTAssertEqual(dense.coveragePercent!, 100, accuracy: 1e-9)
        XCTAssertEqual(dense.gaps, 0)

        var sparse = Whoop4TailProbe()
        for k in 0..<20 { sparse.add(ts: k * 30, confidence: 0, rr: [], spo2Candidate: 0, counter: nil, flagByte: 0x00) }
        XCTAssertEqual(sparse.coveragePercent!, 20.0 * 100 / 571, accuracy: 1e-9)
        XCTAssertEqual(sparse.gaps, 19)
        XCTAssertEqual(sparse.gapSeconds, 570)
        XCTAssertEqual(sparse.longestGap, 30)
        XCTAssertEqual(sparse.logLine?.contains("coverage=3.5% over 0.2 h (gaps>5s=19 total=9 min longest=30 s)"), true)
        XCTAssertEqual(sparse.logLine?.hasSuffix("flag@84 1 values: 0x00=100.0%"), true)
    }

    /// Merging counts the gap between two chunks and adds the byte histograms; the top values are sorted by
    /// count, ties by the lower byte, and capped.
    func testMergeCountsTheBoundaryGapAndAddsFlagBytes() {
        var a = Whoop4TailProbe(), b = Whoop4TailProbe()
        a.add(ts: 0, confidence: nil, rr: [], spo2Candidate: nil, counter: nil, flagByte: 0x21)
        a.add(ts: 1, confidence: nil, rr: [], spo2Candidate: nil, counter: nil, flagByte: 0x20)
        b.add(ts: 41, confidence: nil, rr: [], spo2Candidate: nil, counter: nil, flagByte: 0x20)
        b.add(ts: 42, confidence: nil, rr: [], spo2Candidate: nil, counter: nil, flagByte: 0x01)
        b.add(ts: 43, confidence: nil, rr: [], spo2Candidate: nil, counter: nil, flagByte: 0x00)
        a.merge(b)
        XCTAssertEqual(a.gaps, 1); XCTAssertEqual(a.longestGap, 40)
        XCTAssertEqual(a.flagBytes, [0x00: 1, 0x01: 1, 0x20: 2, 0x21: 1])
        XCTAssertEqual(a.topFlagBytes.map(\.byte), [0x20, 0x00, 0x01])
        XCTAssertEqual(a.logLine?.hasSuffix("flag@84 4 values: 0x20=40.0% 0x00=20.0% 0x01=20.0%"), true)
    }

    /// A record sent out of order is not a gap, and a probe without any `@84` byte says so.
    func testOutOfOrderIsNoGapAndNoFlagSaysDash() {
        var p = Whoop4TailProbe()
        p.add(ts: 100, confidence: nil, rr: [], spo2Candidate: nil, counter: nil)
        p.add(ts: 50, confidence: nil, rr: [], spo2Candidate: nil, counter: nil)
        XCTAssertEqual(p.gaps, 0)
        XCTAssertNil(p.coveragePercent)
        XCTAssertEqual(p.logLine?.hasSuffix("coverage - · flag@84 -"), true)
    }
}
