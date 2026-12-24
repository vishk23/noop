import XCTest
@testable import StrandAnalytics

/// One significance rule for every "is this real?" (Training Load plan Q53).
final class SignificanceRuleTests: XCTestCase {
    func testAFamilyIsCorrectedTogetherAtTheRulesRate() {
        // Alone, p 0.04 is clear; among four tests with nothing else it no longer is.
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.04], pairs: [20]), [true])
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.04, 0.6, 0.7, 0.8], pairs: [20, 20, 20, 20]),
                       [false, false, false, false])
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.001, 0.02, 0.6], pairs: [20, 20, 20]), [true, true, false])
    }

    func testTooFewPairsAreNeverClearAndDoNotEnlargeTheFamily() {
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.0001], pairs: [5]), [false])
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.04, 0.0001], pairs: [20, 3]), [true, false],
                       "the short test neither counts nor makes the family larger")
        XCTAssertEqual(SignificanceRule.clear(pValues: [0.04], pairs: [5], minimum: 5), [true])
    }

    func testTheRankerAndTheRuleAreOne() {
        let p = [0.01, 0.04, 0.03, 0.2]
        XCTAssertEqual(EffectRanker.benjaminiHochberg(pValues: p, q: 0.10), SignificanceRule.benjaminiHochberg(p, q: 0.10))
        XCTAssertEqual(EffectRanker.benjaminiHochbergAdjusted(p), SignificanceRule.adjusted(p))
        XCTAssertEqual(EffectRanker.fdrQ, SignificanceRule.fdrQ)
    }

    func testAStrongLinkOnFewDaysIsNotCalledClearOnAWeakNumberAlone() {
        // r 0.35 over 10 days is not significant; the old fixed |r| ≥ 0.3 gate would have called it a link.
        let weak = Correlation(r: 0.35, n: 10, pApprox: CorrelationEngine.pValue(r: 0.35, n: 10), slope: 1, intercept: 0)
        XCTAssertFalse(SignificanceRule.isClear(weak))
        let real = Correlation(r: 0.6, n: 40, pApprox: CorrelationEngine.pValue(r: 0.6, n: 40), slope: 1, intercept: 0)
        XCTAssertTrue(SignificanceRule.isClear(real))
    }
}
