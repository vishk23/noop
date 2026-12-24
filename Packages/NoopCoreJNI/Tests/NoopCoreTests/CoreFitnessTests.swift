import Foundation
import XCTest
import StrandAnalytics
@testable import NoopCore

/// Android's doors to the fitness test (Q78): the same rule and words as the iPhone, and the list kept in step.
final class CoreFitnessTests: XCTestCase {
    override func setUp() { UserDefaults.standard.removeObject(forKey: FitnessFieldTests.settingsKey) }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: FitnessFieldTests.settingsKey) }

    func testProgressSpeaksTheBannerLine() {
        let p = CoreFitness.progress(["kind": "cooper12", "elapsedSeconds": 300, "meters": 900])
        XCTAssertEqual(p.state, "going")
        XCTAssertEqual(p.line, FitnessTestText.timeLeft(RunTimesText.time(420)))
        let done = CoreFitness.progress(["kind": "cooper12", "elapsedSeconds": 720, "meters": 2_400])
        XCTAssertEqual(done.state, "done")
        XCTAssertEqual(done.vo2max!, FitnessFieldTests.cooper12(meters: 2_400)!, accuracy: 1e-9)
    }

    func testRecordingReturnsTheListAndTheHostListReachesTheCore() {
        let list = CoreFitness.record(["kind": "walkMile", "vo2max": 42.0, "day": "2026-12-01"], today: "2026-12-01")
        XCTAssertEqual(FitnessFieldTests.decode(list).map(\.vo2max), [42])
        UserDefaults.standard.removeObject(forKey: FitnessFieldTests.settingsKey)
        CoreFitness.sync([FitnessFieldTests.settingsKey: list])
        XCTAssertEqual(FitnessFieldTests.stored().count, 1)
        XCTAssertEqual(CoreFitness.testRow(today: "2026-12-01").subtitle,
                       FitnessTestText.last(FitnessFieldTests.stored()[0]))
    }

    /// One measured dimension is not enough to call the whole fitness steady; two are (critique 2026-12-01).
    func testSteadyNeedsTwoMeasuredDimensions() {
        let one = FitnessProfile.profile([.init(dimension: .strength, now: 100, before: 100),
                                          .init(dimension: .endurance, now: nil, before: 40)])
        XCTAssertNil(one.headline)
        XCTAssertEqual(FitnessProfileText.headlineDirection(one), .unknown)
        let two = FitnessProfile.profile([.init(dimension: .strength, now: 100, before: 100),
                                          .init(dimension: .endurance, now: 40, before: 40)])
        XCTAssertEqual(FitnessProfileText.headlineDirection(two), .same)
        XCTAssertEqual(FitnessProfileText.headline(two), String(localized: "Steady: nothing moved more than can be measured"))
    }
}
