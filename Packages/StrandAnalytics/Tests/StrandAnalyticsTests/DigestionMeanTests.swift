import XCTest
@testable import StrandAnalytics

final class DigestionMeanTests: XCTestCase {
    private func summary(_ day: String, digestion: Double?) -> DailyEnergySummary {
        DailyEnergySummary(day: day, estimatedBMR24h: 1_700, basalBurnedSoFar: 1_700, activeBurnedSoFar: 300,
                           totalBurnedSoFar: 2_400, projectedTotalBurn: 2_400,
                           source: .strapWornTime, coverage: EnergyCoverage(energy: 1, movement: 1, hasStrapEstimate: true),
                           confidence: .solid, digestionBurnedSoFar: digestion)
    }

    /// The page's digestion figure is the share the burn was already priced with, averaged over finished days.
    func testTheMeanReadsTheDigestionInsideEachFinishedDay() throws {
        let days = [summary("2026-11-27", digestion: 200), summary("2026-11-28", digestion: 240),
                    summary("2026-11-29", digestion: nil), summary("2026-11-30", digestion: 90)]
        let mean = try XCTUnwrap(Digestion.dailyMean(days, before: "2026-11-30"))
        XCTAssertEqual(mean, 220, accuracy: 0.001)
    }

    func testNoFinishedDayWithDigestionGivesNoFigure() {
        XCTAssertNil(Digestion.dailyMean([summary("2026-11-30", digestion: 90)], before: "2026-11-30"))
        XCTAssertNil(Digestion.dailyMean([summary("2026-11-29", digestion: nil)], before: "2026-11-30"))
    }
}
