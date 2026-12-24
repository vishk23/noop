import XCTest
@testable import StrandAnalytics

/// Intervals in every workout (owner 2026-12-12): the templates' phase order, which sports offer them, and the
/// guidance additions a session uses (pulse phases, "Longer", the 3-2-1).
final class IntervalTemplateTests: XCTestCase {
    func testFourByFourDropsTheLastRecoveryAndKeepsWarmupAndCooldown() {
        let t = IntervalTemplate.builtIn(.fourByFour)
        let kinds = t.phases.map(\.kind)
        XCTAssertEqual(kinds.first, .warmup)
        XCTAssertEqual(kinds.last, .cooldown)
        XCTAssertEqual(kinds.filter { $0 == .work }.count, 4)
        XCTAssertEqual(kinds.filter { $0 == .recovery }.count, 3)
        XCTAssertEqual(Set(t.phases.map(\.id)).count, t.phases.count)
        XCTAssertTrue(IntervalTemplate.builtIns.allSatisfy(\.isValid))
    }

    func testDistanceTemplateNeedsGPS() {
        XCTAssertTrue(IntervalTemplate.builtIn(.eightBy400).requiresGPS)
        XCTAssertFalse(IntervalTemplate.builtIn(.tabata).requiresGPS)
    }

    func testOfferedForEnduranceAndHIITNotForStrengthOrYoga() {
        XCTAssertTrue(IntervalTemplate.offered(forSport: "Running"))
        XCTAssertTrue(IntervalTemplate.offered(forSport: "Cycling"))
        XCTAssertTrue(IntervalTemplate.offered(forSport: "HIIT"))
        XCTAssertFalse(IntervalTemplate.offered(forSport: "Yoga"))
        XCTAssertFalse(IntervalTemplate.offered(forSport: "Weightlifting"))
    }

    func testPulsePhaseEndsAtThePulseButNotBeforeTenSeconds() {
        var plan = WorkoutGuidance(phases: [.init(kind: .recovery, seconds: 180, untilBpm: 120),
                                            .init(kind: .work, seconds: 60)])
        XCTAssertFalse(plan.update(seconds: 5, meters: 0, distanceFresh: false, paused: false, heartRate: 110))
        XCTAssertFalse(plan.update(seconds: 20, meters: 0, distanceFresh: false, paused: false, heartRate: 140))
        XCTAssertTrue(plan.update(seconds: 30, meters: 0, distanceFresh: false, paused: false, heartRate: 118))
        XCTAssertEqual(plan.current?.kind, .work)
        XCTAssertEqual(plan.phaseStartedSeconds, 30)
    }

    func testPulsePhaseWithoutReadingRunsToItsLongestTime() {
        var plan = WorkoutGuidance(phases: [.init(kind: .recovery, seconds: 90, untilBpm: 120),
                                            .init(kind: .work, seconds: 60)])
        XCTAssertFalse(plan.update(seconds: 80, meters: 0, distanceFresh: false, paused: false))
        XCTAssertTrue(plan.update(seconds: 90, meters: 0, distanceFresh: false, paused: false))
    }

    func testLongerAddsThirtySecondsAndCountdownSaysThreeTwoOne() {
        var plan = WorkoutGuidance(phases: [.init(kind: .work, seconds: 60), .init(kind: .recovery, seconds: 60)])
        XCTAssertNil(plan.countdown(seconds: 56, meters: 0))
        XCTAssertEqual(plan.countdown(seconds: 57, meters: 0), 3)
        XCTAssertEqual(plan.countdown(seconds: 59.5, meters: 0), 1)
        XCTAssertTrue(plan.extendCurrent())
        XCTAssertNil(plan.countdown(seconds: 59, meters: 0))
        XCTAssertFalse(plan.update(seconds: 80, meters: 0, distanceFresh: false, paused: false))
        XCTAssertTrue(plan.update(seconds: 90, meters: 0, distanceFresh: false, paused: false))
    }

    func testOwnCopyOfABuiltInIsNoLongerBuiltIn() {
        let t = IntervalTemplate.builtIn(.pyramid)
        let mine = t.ownCopy(name: "Mine")
        XCTAssertNil(mine.builtIn)
        XCTAssertNotEqual(mine.id, t.id)
        XCTAssertEqual(mine.phases.count, t.phases.count)
    }
}
