import XCTest
@testable import StrandCore
import StrandTraining

/// The lighter-week signal for Studio plans (round-2 plan A.4).
final class LighterWeekReadingStudioTests: XCTestCase {
    private func lift(_ id: String, _ first: String, _ day: TrainingWeekday) -> StudioSession {
        StudioSession(id: id, family: .strength, effort: .hard, title: "Full body", weekday: day, minutes: 50,
                      content: .strength(StudioStrength(exercises: [
                        StudioExercise(id: "a", exerciseId: first, sets: [StudioSet(kind: .working, repsMin: 5)]),
                        StudioExercise(id: "b", exerciseId: "curl", sets: [StudioSet(kind: .working, repsMin: 10)]),
                      ])))
    }

    private func plan(lighterEvery: Int = 0, taper: Bool = false) -> StudioPlan {
        let template = [lift("a", "squat", .monday), lift("b", "bench", .thursday)]
        var phases = [StudioPhase(kind: .build, weeks: 4, template: template,
                                  growth: StudioGrowth(lighterEvery: lighterEvery))]
        if taper { phases.append(StudioPhase(kind: .taper, weeks: 1, template: template)) }
        return StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "g", kind: .strength)]),
                          availability: StudioAvailability(days: []), setup: StudioSetup(), startDay: "2026-12-14",
                          phases: phases, createdAt: 0)
    }

    /// Seven sessions of a lift: four steady at 100 kg, then three below the spread, the last one on `last`.
    private func falling(last: String = "2026-12-20") -> [LighterWeekOffer.Session] {
        let days = ["2026-11-16", "2026-11-20", "2026-11-24", "2026-11-28", "2026-12-08", "2026-12-14", last]
        return days.enumerated().map { i, d in LighterWeekOffer.Session(day: d, e1rmKg: i < 4 ? 100 + Double(i % 2) : 90) }
    }

    private func offer(_ p: StudioPlan, week: Int = 1, dieting: Bool = false,
                       answeredThrough: String? = nil) -> LighterWeekOffer.Offer? {
        LighterWeekReading.studioOffer(plan: p, weekIndex: week, today: "2026-12-22", dieting: dieting,
                                       answeredThrough: answeredThrough) { _ in falling() }
    }

    func testMainLiftsAreEachSessionsFirstExerciseOnce() {
        let week = [lift("b", "bench", .thursday), lift("a", "squat", .monday), lift("c", "squat", .saturday)]
        XCTAssertEqual(LighterWeekReading.studioMainLifts(week), ["squat", "bench"])
    }

    func testThreeFallingSessionsGiveAnOffer() throws {
        let o = try XCTUnwrap(offer(plan()))
        XCTAssertEqual(o.lifts, ["squat", "bench"])
        XCTAssertEqual(o.throughDay, "2026-12-20")
    }

    func testNoOfferDuringAWeightLossDietOrOnceAnswered() {
        XCTAssertNil(offer(plan(), dieting: true))
        XCTAssertNil(offer(plan(), answeredThrough: "2026-12-20"))
    }

    func testNoOfferForAWeekThatIsAlreadyLighterOrATaper() {
        // lighterEvery 2: week index 1 is the phase's second week, a lighter one.
        XCTAssertNil(offer(plan(lighterEvery: 2), week: 1))
        XCTAssertNil(offer(plan(taper: true), week: 4))
        XCTAssertNotNil(offer(plan(taper: true), week: 2))
    }
}
