import XCTest
@testable import StrandTraining

/// The athlete profile as up to three sentences (round 2 B.4.7).
final class StudioProfileStoryTests: XCTestCase {

    private func est(_ v: Double, _ basis: StudioEstimate.Basis = .personal) -> StudioEstimate {
        StudioEstimate(value: v, low: v * 0.8, high: v * 1.2, basis: basis, observations: 6)
    }

    func testOwnValuesBecomeSentences() {
        var p = AthleteProfile(experience: .intermediate, computedFor: "2026-12-11")
        p.recoveryHours = [.heavyUpperBody: est(20), .longEndurance: est(41), .intervals: est(30)]
        p.adherenceByWeekday = [.tuesday: est(0.9), .saturday: est(0.95), .thursday: est(0.4), .monday: est(0.75)]
        p.durationKept = est(0.92)
        XCTAssertEqual(StudioProfileStory.sentences(p), [
            .recovers(fast: .heavyUpperBody, fastHours: 20, slow: .longEndurance, slowHours: 41),
            .bestDays([.saturday, .tuesday]),
            .keepsLength(percent: 92),
        ])
    }

    func testPopulationValuesSayNothingAboutTheWearer() {
        var p = AthleteProfile(experience: .beginner, computedFor: "2026-12-11")
        p.recoveryHours = [.heavyUpperBody: est(20, .population), .longEndurance: est(48, .population)]
        p.adherenceByWeekday = [.tuesday: est(0.9, .population)]
        p.durationKept = est(0.9, .population)
        XCTAssertEqual(StudioProfileStory.sentences(p), [])
    }

    func testCloseRecoveriesAndAllGoodDaysAreLeftOut() {
        var p = AthleteProfile(experience: .intermediate, computedFor: "2026-12-11")
        p.recoveryHours = [.heavyUpperBody: est(24), .longEndurance: est(28)]
        p.adherenceByWeekday = [.tuesday: est(0.9), .saturday: est(0.95)]
        XCTAssertEqual(StudioProfileStory.sentences(p), [])
    }
}
