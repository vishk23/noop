import XCTest
@testable import StrandTraining

final class GuidedPlayerTests: XCTestCase {

    private func intervals() -> StudioSession {
        StudioSession(family: .running, effort: .hard, title: "Intervals", weekday: .tuesday, minutes: 40, isKey: true,
                      content: .endurance(StudioEndurance(steps: [
                          StudioStep(role: .warmup, length: .seconds(600), target: .effort(.easy)),
                          StudioStep(role: .work, length: .seconds(180), children: [
                              StudioStep(role: .work, length: .seconds(180), target: .effort(.hard)),
                              StudioStep(role: .recover, length: .untilHeartRateBelow(bpm: 120, maxSeconds: 180),
                                         target: .effort(.recovery))
                          ], repeats: 2),
                          StudioStep(role: .cooldown, length: .seconds(300), target: .effort(.easy))
                      ])))
    }

    func testWalksTimedStepsAndFiresMarksOnce() {
        var player = GuidedPlayer(steps: GuidedScript.make(session: intervals(), profile: nil))
        XCTAssertEqual(player.startEvent()?.cue, .start)
        var cues: [GuidedStep.Cue] = []
        for _ in 0..<300 { cues += player.tick(seconds: 1, heartRate: 150).map(\.cue) }
        XCTAssertEqual(cues.filter { $0 == .halfway }.count, 1, "halfway of the 10-minute warm-up, once")
        for _ in 0..<300 { cues += player.tick(seconds: 1, heartRate: 150).map(\.cue) }
        XCTAssertEqual(player.step?.role, .work, "the warm-up ended after 600 s")
        XCTAssertEqual(player.stepSeconds, 0)
    }

    func testCountsPulseRangeSecondsAndSkippedSteps() {
        var steps = GuidedScript.make(session: intervals(), profile: nil)
        steps[0].heartRateBand = 120...140
        var player = GuidedPlayer(steps: steps)
        XCTAssertNil(player.inBandShare, "no pulse read yet")
        for _ in 0..<30 { _ = player.tick(seconds: 1, heartRate: 130) }
        for _ in 0..<10 { _ = player.tick(seconds: 1, heartRate: 150) }
        for _ in 0..<10 { _ = player.tick(seconds: 1, heartRate: nil) }
        XCTAssertEqual(player.secondsWithBand, 40, "seconds without a pulse do not count")
        XCTAssertEqual(player.secondsInBand, 30)
        XCTAssertEqual(player.inBandShare ?? 0, 0.75, accuracy: 0.001)
        _ = player.skip()
        XCTAssertEqual(player.skippedSteps, 1, "the warm-up ended early")
        _ = player.tick(seconds: 180)
        XCTAssertEqual(player.step?.role, .recover)
        _ = player.skip()
        XCTAssertEqual(player.skippedSteps, 1, "ending a pulse recovery early is not a skipped step")
        XCTAssertEqual(player.stepCount, steps.filter { $0.startCue != .done }.count)
    }

    func testTheRecapCountsStepsGoalsAndWhatComesNext() {
        let goal = StudioGoal(id: "g1", kind: .endurance)
        var session = intervals()
        session.serves = ["g1"]
        var easy = StudioSession(id: "easy", family: .running, effort: .easy, title: "Easy run", weekday: .thursday,
                                 minutes: 40, serves: ["g1"], content: .endurance(StudioEndurance(steps: [
                                    StudioStep(role: .steady, length: .seconds(2400), target: .effort(.easy))])))
        easy.weekday = .thursday
        let plan = StudioPlan(title: "T", goals: StudioGoalStack([goal]),
                              availability: StudioAvailability(days: [.init(weekday: .tuesday, minutes: 60)]),
                              setup: StudioSetup(), startDay: "2026-12-14",
                              phases: [StudioPhase(kind: .base, weeks: 2, template: [session, easy])], createdAt: 0)
        var player = GuidedPlayer(steps: GuidedScript.make(session: session, profile: nil))
        while !player.isFinished { _ = player.tick(seconds: 60, heartRate: 110) }
        let recap = StudioSessionRecap.make(plan: plan, session: session, day: "2026-12-15", seconds: 2_430,
                                            player: player, doneThisWeek: [], doneBefore: 0)
        XCTAssertEqual(recap.minutes, 41)
        XCTAssertEqual(recap.stepsDone, recap.stepsTotal)
        XCTAssertEqual(recap.goals.map { "\($0.done)/\($0.planned)" }, ["1/2"])
        XCTAssertEqual(recap.next?.day, "2026-12-17")
        XCTAssertEqual(recap.next?.session.id, "easy")
        XCTAssertTrue(recap.isFirst)
        XCTAssertNil(recap.inBandPercent, "no step had a pulse range")
        let later = StudioSessionRecap.make(plan: plan, session: session, day: "2026-12-15", seconds: 600,
                                            player: nil, doneThisWeek: ["easy"], doneBefore: 3)
        XCTAssertEqual(later.goals.first?.done, 2)
        XCTAssertNil(later.stepsTotal)
        XCTAssertFalse(later.isFirst)
    }

    func testHeartRateRecoveryEndsOnThePulseOrItsCap() {
        var player = GuidedPlayer(steps: GuidedScript.make(session: intervals(), profile: nil))
        _ = player.tick(seconds: 600)
        _ = player.tick(seconds: 180)
        XCTAssertEqual(player.step?.role, .recover)
        _ = player.tick(seconds: 5, heartRate: 110)
        XCTAssertEqual(player.step?.role, .recover, "too early to trust one low reading")
        let events = player.tick(seconds: 10, heartRate: 110)
        XCTAssertEqual(player.step?.role, .work, "pulse below 120 after the minimum ends the recovery")
        XCTAssertFalse(events.isEmpty)
        _ = player.tick(seconds: 180)
        XCTAssertEqual(player.step?.role, .recover)
        _ = player.tick(seconds: 180, heartRate: 150)
        XCTAssertEqual(player.step?.role, .cooldown, "the cap ends a recovery the pulse never reached")
    }

    func testFinishesAndIgnoresTicksAfterwards() {
        var player = GuidedPlayer(steps: GuidedScript.make(session: intervals(), profile: nil))
        for _ in 0..<200 { _ = player.skip() }
        XCTAssertTrue(player.isFinished)
        XCTAssertTrue(player.tick(seconds: 10).isEmpty)
    }

    func testPauseStopsTheClock() {
        var player = GuidedPlayer(steps: GuidedScript.make(session: intervals(), profile: nil))
        player.setPaused(true)
        _ = player.tick(seconds: 100)
        XCTAssertEqual(player.totalSeconds, 0)
        player.setPaused(false)
        _ = player.tick(seconds: 100)
        XCTAssertEqual(player.totalSeconds, 100)
        XCTAssertEqual(player.secondsLeft, 500)
    }

    func testDistanceStepEndsOnMeters() {
        let session = StudioSession(family: .running, effort: .tempo, title: "Tempo", weekday: .friday, minutes: 20,
                                    content: .endurance(StudioEndurance(steps: [
                                        StudioStep(role: .work, length: .meters(1000), target: .effort(.tempo)),
                                        StudioStep(role: .cooldown, length: .seconds(60))
                                    ])))
        var player = GuidedPlayer(steps: GuidedScript.make(session: session, profile: nil))
        _ = player.tick(seconds: 100, meters: 600)
        XCTAssertEqual(player.metersLeft ?? -1, 400, accuracy: 0.001)
        _ = player.tick(seconds: 100, meters: 450)
        XCTAssertEqual(player.step?.role, .cooldown)
    }
}
