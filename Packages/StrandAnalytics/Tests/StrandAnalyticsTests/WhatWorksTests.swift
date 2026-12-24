import XCTest
@testable import StrandAnalytics

/// "What works for you" (Q50 to Q52, Q75): first impression from 20 sessions, clear only from 40 and when it holds.
final class WhatWorksTests: XCTestCase {
    /// Sessions every other day back from `today`, factor on every third, with an effect of `effect`.
    private func pair(_ id: String, count: Int, effect: Double, seed: UInt64) -> WhatWorks.Pair {
        var rng = SeededRandom(seed: seed)
        var sessions: [WhatWorks.Session] = []
        var factor: Set<String> = []
        for i in 0..<count {
            let day = WeeklyDigestEngine.addDays("2026-12-01", -2 * (count - 1 - i))
            let has = i % 3 == 0
            if has { factor.insert(day) }
            sessions.append(.init(day: day, value: rng.gauss() + (has ? effect : 0)))
        }
        return .init(id: id, factorDays: factor, sessions: sessions)
    }

    func testTooFewSessionsSayNotEnough() {
        let f = WhatWorks.evaluate([pair("a", count: 15, effect: 2, seed: 1)], today: "2026-12-01")
        XCTAssertEqual(f.first?.stage, .notEnough)
    }

    func testBetweenTwentyAndFortyOnlyAFirstImpression() {
        let f = WhatWorks.evaluate([pair("a", count: 30, effect: 3, seed: 2)], today: "2026-12-01")
        XCTAssertEqual(f.first?.stage, .firstImpression)
        XCTAssertNotNil(f.first?.low)
    }

    func testALargeEffectThatHoldsIsClearAndNoiseRarelyIs() {
        var bigClear = 0, noiseClear = 0
        for seed in UInt64(10)..<UInt64(50) {
            let f = WhatWorks.evaluate([pair("big", count: 70, effect: 2.5, seed: seed),
                                        pair("none", count: 70, effect: 0, seed: seed + 1000)], today: "2026-12-01")
            if f.first(where: { $0.id == "big" })?.stage == .clear { bigClear += 1 }
            if f.first(where: { $0.id == "none" })?.stage == .clear { noiseClear += 1 }
        }
        XCTAssertGreaterThanOrEqual(bigClear, 36, "a large effect is found nearly always")
        XCTAssertLessThanOrEqual(noiseClear, 4, "noise is called clear about one time in twenty at most")
    }
}

/// A small deterministic generator for the tests (xorshift with Box–Muller).
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
    mutating func gauss() -> Double {
        let u = max(next(), 1e-9), v = next()
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}
