import XCTest
@testable import StrandTraining

/// The lighter week an own plan is offered (Q75): only when the main lifts really fall, never during a diet, never
/// for a published system, and once taken it eases a week of sessions through the one block funnel.
final class LighterWeekOfferTests: XCTestCase {

    private func day(_ offset: Int) -> String { PlannedWeek.addDays("2026-12-01", offset) }

    /// Twice a week for six weeks around 100 kg, then three sessions as given.
    private func lift(recent: [Double], baseline: [Double] = [99, 101, 100, 102, 98, 100, 101, 99]) -> [LighterWeekOffer.Session] {
        var sessions: [LighterWeekOffer.Session] = []
        for (index, value) in baseline.enumerated() { sessions.append(.init(day: day(-40 + index * 4), e1rmKg: value)) }
        for (index, value) in recent.enumerated() { sessions.append(.init(day: day(-6 + index * 3), e1rmKg: value)) }
        return sessions
    }

    func testThreeSessionsBelowTheUsualSpreadOfferALighterWeek() {
        let offer = LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [95, 94, 95]))], today: day(0),
                                              dieting: false)
        XCTAssertEqual(offer?.lifts, ["squat"])
        XCTAssertEqual(offer?.throughDay, day(0))
    }

    func testOneBadSessionIsNoReason() {
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [100, 94, 101]))], today: day(0),
                                               dieting: false))
    }

    func testADipInsideTheUsualSpreadIsNoReason() {
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [99, 98.5, 99]))], today: day(0),
                                               dieting: false))
    }

    func testAFlatLiftDoesNotReadEveryKiloAsAFall() {
        let flat = Array(repeating: 100.0, count: 8)
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [99, 99, 99], baseline: flat))],
                                               today: day(0), dieting: false))
        XCTAssertNotNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [97, 97, 97], baseline: flat))],
                                                  today: day(0), dieting: false))
    }

    func testNeverDuringADiet() {
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [90, 90, 90]))], today: day(0),
                                               dieting: true))
    }

    func testOneFallingLiftAmongSeveralSteadyOnesIsNoReason() {
        let lifts: [(id: String, sessions: [LighterWeekOffer.Session])] = [
            ("squat", lift(recent: [90, 90, 90])), ("bench", lift(recent: [100, 101, 100])),
            ("row", lift(recent: [100, 100, 99]))]
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: lifts, today: day(0), dieting: false))
    }

    func testAnAnswerHoldsUntilANewerSession() {
        let sessions = lift(recent: [95, 94, 95])
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", sessions)], today: day(2), dieting: false,
                                               answeredThrough: day(0)))
    }

    func testAThinLogSaysNothing() {
        XCTAssertNil(LighterWeekOffer.evaluate(lifts: [("squat", lift(recent: [80, 80, 80], baseline: [100, 100]))],
                                               today: day(0), dieting: false))
    }

    func testATakenLighterWeekEasesSevenDaysThenEnds() {
        var program = TrainingProgram(title: "Own")
        program.targets.lighterWeekFrom = day(0)
        XCTAssertEqual(TrainingBlockState.resolve(program: program, today: day(0))?.loadFactor, 0.9)
        XCTAssertEqual(TrainingBlockState.resolve(program: program, today: day(6))?.isDeload, true)
        XCTAssertNil(TrainingBlockState.resolve(program: program, today: day(7)))
        XCTAssertNil(TrainingBlockState.resolve(program: program, today: day(-1)))
    }

    func testOnlyOwnPlansWithoutScheduledLighterWeeksAreOffered() {
        var program = TrainingProgram(title: "Own")
        program.isActive = true
        program.origin = .builder
        XCTAssertTrue(LighterWeekOffer.applies(to: program, today: day(0)))
        var published = program
        published.origin = TrainingProgramOrigin(kind: .published)
        XCTAssertFalse(LighterWeekOffer.applies(to: published, today: day(0)))
        var withBlock = program
        withBlock.block = TrainingProgramBlock(weeks: 8, startedOn: day(-7))
        XCTAssertFalse(LighterWeekOffer.applies(to: withBlock, today: day(0)))
        var resting = program
        resting.targets.lighterWeekFrom = day(-2)
        XCTAssertFalse(LighterWeekOffer.applies(to: resting, today: day(0)), "not inside a lighter week already")
    }
}
