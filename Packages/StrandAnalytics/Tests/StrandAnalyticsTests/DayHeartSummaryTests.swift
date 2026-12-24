import XCTest
@testable import StrandAnalytics

final class DayHeartSummaryTests: XCTestCase {
    private func hour(_ ts: Int, _ level: Double?) -> DaytimeStress.HourPoint {
        DaytimeStress.HourPoint(hour: 0, startTs: ts, level: level, meanHR: nil, rmssd: nil)
    }

    func testFiguresComeFromTheirOwnSpans() {
        let samples: [(ts: Int, bpm: Double)] = [(0, 62), (600, 55), (1_200, 58), (5_000, 110), (6_000, 110),
                                                 (7_000, 0), (9_999, 140)]
        let s = DayHeartSummary.make(samples: samples, sleep: 0...1_200, restingBpm: 55,
                                     stress: [], now: 8_000)
        XCTAssertEqual(s.asleepLowBpm, 55)
        XCTAssertEqual(s.peakBpm, 110)
        XCTAssertEqual(s.peakTs, 6_000, "the later of two equal peaks, and nothing after now")
        XCTAssertEqual(s.restingBpm, 55)
        XCTAssertNil(s.stressNow)
    }

    func testStressNowNeedsARecentPointAndHighCountsHalfHours() {
        let now = 20_000
        let stress = [hour(10_000, 2.5), hour(11_800, 2.1), hour(13_600, 1.2), hour(15_400, nil), hour(17_200, 1.4)]
        let s = DayHeartSummary.make(samples: [], sleep: nil, restingBpm: nil, stress: stress, now: now)
        XCTAssertEqual(s.stressNow, 1.4)
        XCTAssertEqual(s.highStressMinutes, 60)
        let stale = DayHeartSummary.make(samples: [], sleep: nil, restingBpm: 0, stress: stress, now: now + 7_300)
        XCTAssertNil(stale.stressNow)
        XCTAssertNil(stale.restingBpm)
    }
}
