import XCTest
@testable import StrandTraining

/// AgeLess lever "Into my plan" (round 2 C.P2.3).
final class StudioAddDoseTests: XCTestCase {

    private func run(_ id: String, _ day: TrainingWeekday, _ minutes: Int = 40) -> StudioSession {
        StudioSession(id: id, family: .running, effort: .easy, title: "Easy run", weekday: day, minutes: minutes,
                      content: .endurance(StudioEndurance(steps: [
                        StudioStep(id: "w", role: .warmup, length: .seconds(300), target: .effort(.recovery)),
                        StudioStep(id: "m", role: .steady, length: .seconds((minutes - 10) * 60), target: .effort(.easy)),
                        StudioStep(id: "c", role: .cooldown, length: .seconds(300), target: .effort(.recovery)),
                      ])))
    }

    private func lift(_ day: TrainingWeekday) -> StudioSession {
        StudioSession(id: "l", family: .strength, effort: .hard, title: "Full body", weekday: day, minutes: 45,
                      content: .strength(StudioStrength(exercises: ["a", "b", "c", "d"].map {
                          StudioExercise(id: $0, exerciseId: $0, sets: [StudioSet(kind: .working, repsMin: 5, rir: 2)])
                      })))
    }

    private func plan(_ template: [StudioSession], days: [TrainingWeekday] = TrainingWeekday.allCases,
                      minutes: Int = 60) -> StudioPlan {
        StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "h", kind: .health)]),
                   availability: StudioAvailability(days: days.map { .init(weekday: $0, minutes: minutes) }),
                   setup: StudioSetup(), startDay: "2026-12-14",
                   phases: [StudioPhase(kind: .base, weeks: 3, template: template),
                            StudioPhase(kind: .build, weeks: 3, template: template)], createdAt: 0)
    }

    func testStrengthAddsAShortSessionFromNextWeekOnAFreeDay() throws {
        let p = plan([lift(.monday), run("e", .wednesday)])
        let added = try XCTUnwrap(StudioAddDose.add(.strength, to: p, fromWeek: 1, catalog: []))
        XCTAssertEqual(added.week(0), p.week(0), "this week stays")
        for w in 1..<added.totalWeeks {
            let new = added.week(w).filter { $0.id.hasPrefix("agelessStrength") }
            XCTAssertEqual(new.count, 1)
            XCTAssertEqual(new.first?.minutes, StudioAddDose.Component.strength.minutes)
            XCTAssertNotEqual(new.first?.weekday, .tuesday, "not next to Monday's strength")
            XCTAssertNotEqual(new.first?.weekday, .sunday)
        }
    }

    func testEasyMinutesStayWithinTheDay() throws {
        let p = plan([run("e1", .tuesday), run("e2", .thursday)], minutes: 50)
        let added = try XCTUnwrap(StudioAddDose.add(.zone13, to: p, fromWeek: 1, catalog: []))
        let before = p.week(1).reduce(0) { $0 + $1.minutes }
        let after = added.week(1).reduce(0) { $0 + $1.minutes }
        XCTAssertGreaterThan(after, before)
        XCTAssertTrue(added.week(1).allSatisfy { $0.minutes <= 50 })
    }

    func testHardMinutesTurnOneEasySessionIntoIntervals() throws {
        let p = plan([run("e1", .tuesday, 45), run("e2", .thursday, 35)])
        let added = try XCTUnwrap(StudioAddDose.add(.zone45, to: p, fromWeek: 1, catalog: []))
        let hard = added.week(1).filter { $0.effort == .hard }
        XCTAssertEqual(hard.map(\.id), ["e1"])
        XCTAssertEqual(hard.first?.minutes, 45)
    }

    func testNothingFitsGivesNil() {
        let full = plan([run("e", .monday, 20)], days: [.monday], minutes: 20)
        XCTAssertNil(StudioAddDose.add(.strength, to: full, fromWeek: 1, catalog: []))
        XCTAssertNil(StudioAddDose.add(.zone45, to: full, fromWeek: 1, catalog: []))
    }
}
