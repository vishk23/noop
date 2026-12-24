import XCTest
@testable import StrandTraining

/// The strength planner's board: sore spots, wanted regions, chosen exercises and the guided path.
final class PlanShapingTests: XCTestCase {

    private var library: [TrainingExercise] {
        TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises
    }

    private func draft(_ request: PlanRequest) -> PlanDraft {
        PlanBuilder.draft(request, exercises: library, now: 1_000)
    }

    private func patterns(_ draft: PlanDraft) -> [TrainingMovementPattern] {
        draft.routines.flatMap { $0.exercises.compactMap { draft.slots[$0.id]?.pattern } }
    }

    private func exerciseIds(_ draft: PlanDraft) -> [String] {
        draft.routines.flatMap { $0.exercises.map(\.exerciseId) }
    }

    // MARK: Stability

    /// Turning a lever changes only what it is about: fewer minutes cut accessories, never a main lift, and the
    /// exercises that stay are the same ones.
    func testFewerMinutesKeepsTheSameExercises() {
        let long = draft(PlanRequest(daysPerWeek: 3, minutesPerSession: 90))
        let short = draft(PlanRequest(daysPerWeek: 3, minutesPerSession: 30))
        for (a, b) in zip(long.routines, short.routines) {
            let kept = b.exercises.map(\.exerciseId)
            XCTAssertEqual(Array(a.exercises.map(\.exerciseId).prefix(kept.count)), kept)
        }
    }

    /// The experience and the lean change sets and repetitions, not which exercises are in the plan.
    func testExperienceChangesThePrescriptionNotTheExercises() {
        let beginner = draft(PlanRequest(daysPerWeek: 4, experience: .beginner, minutesPerSession: 120))
        let advanced = draft(PlanRequest(daysPerWeek: 4, experience: .advanced, minutesPerSession: 120))
        XCTAssertEqual(exerciseIds(beginner), exerciseIds(advanced))
    }

    /// The same answers give the same board twice, reasons and slots included.
    func testTheSameAnswersGiveTheSameBoard() {
        var request = PlanRequest(daysPerWeek: 4)
        request.focus = [.back]
        request.spare = [.knee]
        let a = draft(request), b = draft(request)
        XCTAssertEqual(exerciseIds(a), exerciseIds(b))
        XCTAssertEqual(Set(a.reasons.values), Set(b.reasons.values))
    }

    // MARK: Pins

    /// An exercise chosen on the board stays through a change of days, which renames every session.
    func testAChosenExerciseSurvivesAChangeOfDays() {
        let first = draft(PlanRequest(daysPerWeek: 3))
        guard let entry = first.routines.first?.exercises.first, let slot = first.slots[entry.id],
              let other = PlanBuilder.candidates(
                  for: slot.pattern, slot: .main(slot.pattern),
                  from: library.compactMap { e in TrainingMuscleProjection.anatomy(for: e).map { (e, $0) } },
                  equipment: [], used: [entry.exerciseId]).first
        else { return XCTFail("no alternative to swap to") }
        var request = PlanRequest(daysPerWeek: 4)
        request.pins = [PlanPin(pattern: slot.pattern, occurrence: slot.occurrence, exerciseId: other.id)]
        let rebuilt = draft(request)
        XCTAssertTrue(exerciseIds(rebuilt).contains(other.id))
        XCTAssertTrue(rebuilt.reasons.values.contains(.chosen))
    }

    /// A swap stays on its slot when the body card changes: a focus region adds its own slots and a spared part
    /// drops accessories, and neither renumbers the slots that were there.
    func testAPinStaysOnItsSlotWhenFocusOrSparingChanges() {
        let anatomy = library.compactMap { e in TrainingMuscleProjection.anatomy(for: e).map { (e, $0) } }
        let first = draft(PlanRequest(daysPerWeek: 4))
        // The last session holding a main horizontal push: the slot most likely to be renumbered.
        guard let routine = first.routines.last(where: { r in
                  r.exercises.contains { first.slots[$0.id]?.pattern == .horizontalPush }
              }),
              let entry = routine.exercises.first(where: { first.slots[$0.id]?.pattern == .horizontalPush }),
              let slot = first.slots[entry.id],
              let other = PlanBuilder.candidates(for: .horizontalPush, slot: .main(.horizontalPush), from: anatomy,
                                                 equipment: [], used: Set(routine.exercises.map(\.exerciseId))).first
        else { return XCTFail("no horizontal push to swap") }
        for change in 0..<2 {
            var request = PlanRequest(daysPerWeek: 4)
            request.pins = [PlanPin(pattern: slot.pattern, occurrence: slot.occurrence, exerciseId: other.id)]
            if change == 0 { request.focus = [.chest] } else { request.spare = [.elbow] }
            let rebuilt = draft(request)
            let sameSession = rebuilt.routines.first { $0.title == routine.title }
            XCTAssertTrue(sameSession?.exercises.contains { $0.exerciseId == other.id } == true,
                          "change \(change): the swap left its session")
            XCTAssertEqual(rebuilt.reasons.values.filter { $0 == .chosen }.count, 1, "change \(change)")
        }
    }

    /// Moving a session counts every session of the split, also one that found no exercises and is not on the
    /// board, so the move is not dropped for a short list.
    func testAMoveKeepsEverySessionOfTheSplit() {
        var request = PlanRequest(daysPerWeek: 4)
        let usual = PlanBuilder.weekShape(request).map(\.weekday)
        guard let from = usual.first, let to = TrainingWeekday.allCases.first(where: { !usual.contains($0) }),
              let moved = PlanBuilder.moving(request, from: from, to: to) else { return XCTFail("nothing to move") }
        XCTAssertEqual(moved.count, usual.count)
        XCTAssertEqual(moved.first, to)
        request.weekdays = moved
        XCTAssertEqual(PlanBuilder.weekShape(request).map(\.weekday), moved)
        // Onto a day another session holds: the two swap.
        let swapped = PlanBuilder.moving(PlanRequest(daysPerWeek: 4), from: usual[0], to: usual[1])
        XCTAssertEqual(swapped?[0], usual[1])
        XCTAssertEqual(swapped?[1], usual[0])
        XCTAssertNil(PlanBuilder.moving(PlanRequest(daysPerWeek: 4), from: usual[0], to: usual[0]))
    }

    /// A pin never puts an exercise into a session that already holds it.
    func testAPinNeverDoublesAnExerciseInASession() {
        let first = draft(PlanRequest(daysPerWeek: 3, minutesPerSession: 120))
        guard let routine = first.routines.first, routine.exercises.count > 1,
              let main = routine.exercises.first, let extra = routine.exercises.last,
              let slot = first.slots[extra.id] else { return XCTFail("no session to test") }
        var request = PlanRequest(daysPerWeek: 3, minutesPerSession: 120)
        request.pins = [PlanPin(pattern: slot.pattern, occurrence: slot.occurrence, exerciseId: main.exerciseId)]
        for routine in draft(request).routines {
            let ids = routine.exercises.map(\.exerciseId)
            XCTAssertEqual(ids.count, Set(ids).count, "\(ids)")
        }
    }

    /// A pin for equipment the wearer no longer has gives way to what they have.
    func testAPinNeedsTheEquipment() {
        let barbell = library.first { $0.equipmentIds.map(TrainingEquipmentCatalog.canonical).contains("barbell")
            && TrainingMuscleProjection.anatomy(for: $0)?.movementPattern == .squat }
        guard let barbell else { return XCTFail("no barbell squat in the library") }
        var request = PlanRequest(daysPerWeek: 3, equipment: ["dumbbell"])
        request.pins = [PlanPin(pattern: .squat, occurrence: 0, exerciseId: barbell.id)]
        XCTAssertFalse(exerciseIds(draft(request)).contains(barbell.id))
    }

    // MARK: Spare

    /// A sore knee leaves lunges and leg extensions out and fills the squat without a barbell.
    func testASoreKneeIsSpared() {
        var request = PlanRequest(daysPerWeek: 4, minutesPerSession: 120)
        request.spare = [.knee]
        let board = draft(request)
        let used = patterns(board)
        XCTAssertFalse(used.contains(.kneeExtension))
        XCTAssertTrue(used.contains(.squat), "a main lift is never dropped for a sore spot")
        let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for routine in board.routines {
            for entry in routine.exercises where board.slots[entry.id]?.pattern == .squat {
                let ids = byId[entry.exerciseId]?.equipmentIds.map(TrainingEquipmentCatalog.canonical) ?? []
                XCTAssertFalse(ids.contains("barbell"), "\(entry.exerciseId)")
                XCTAssertEqual(board.reasons[entry.id], .spares(.knee))
            }
        }
    }

    /// The chip that says a spot is spared is only on exercises that are actually gentler.
    func testNoSparingChipOnABarbell() {
        var request = PlanRequest(daysPerWeek: 3, equipment: ["barbell", "squat-rack", "bench"])
        request.spare = [.back]
        let board = draft(request)
        let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for routine in board.routines {
            for entry in routine.exercises {
                guard case .spares = board.reasons[entry.id] else { continue }
                let ids = byId[entry.exerciseId]?.equipmentIds.map(TrainingEquipmentCatalog.canonical) ?? []
                XCTAssertFalse(ids.contains("barbell"))
            }
        }
    }

    // MARK: Focus

    /// A wide back gets one more back accessory in each session that trains the upper body, and it outlasts the
    /// ordinary extras when time is short.
    func testFocusAddsWorkThatSurvivesTrimming() {
        var request = PlanRequest(daysPerWeek: 4, minutesPerSession: 120)
        let plain = draft(request)
        request.focus = [.back]
        let focused = draft(request)
        let plainPulls = patterns(plain).filter { $0 == .verticalPull }.count
        let focusPulls = patterns(focused).filter { $0 == .verticalPull }.count
        XCTAssertEqual(focusPulls, plainPulls + 2, "two upper sessions in a four-day week")
        XCTAssertEqual(focused.reasons.values.filter { $0 == .focus(.back) }.count, 2)

        request.minutesPerSession = 45
        let short = draft(request)
        XCTAssertEqual(short.reasons.values.filter { $0 == .focus(.back) }.count, 2)
    }

    /// A focus extra on a lean equipment list never repeats the session's own main lift.
    func testNoSessionHoldsTheSameExerciseTwice() {
        for equipment in [Set<String>(), ["bodyweight", "dumbbell", "band"], ["bodyweight", "pull-up-bar"]] {
            for days in 2...6 {
                var request = PlanRequest(daysPerWeek: days, equipment: equipment, minutesPerSession: 120)
                request.focus = [.chest, .back, .shoulders, .arms, .core, .legs]
                request.spare = [.knee]
                for routine in draft(request).routines {
                    let ids = routine.exercises.map(\.exerciseId)
                    XCTAssertEqual(ids.count, Set(ids).count, "\(days) days, \(equipment): \(ids)")
                }
            }
        }
    }

    // MARK: Path

    func testAKnownWearerSeesThePlanAtOnceAndFewerCards() {
        let path = PlanIntake.path(.init(experience: .init(experience: .intermediate, regularWeeks: 40),
                                         typicalDays: 4, equipmentKnown: true, healthAnswered: true,
                                         hasEatingPlan: true))
        XCTAssertEqual(path.cards, [.goal, .week, .body])
        XCTAssertEqual(path.planVisibleAfter, 0)
        XCTAssertEqual(path.prefill.daysPerWeek, 4)
        XCTAssertEqual(path.prefill.experience, .intermediate)
    }

    func testANewWearerSeesThePlanAfterGoalAndPlace() {
        let path = PlanIntake.path(.init())
        XCTAssertEqual(path.cards, [.goal, .week, .place, .body, .health, .nutrition])
        XCTAssertEqual(path.planVisibleAfter, 3)
        XCTAssertLessThanOrEqual(path.cards.count, 6)
    }

    func testTypicalDaysNeedsAHabit() {
        let today = "2026-12-07"
        let weeks = (1...8).map { PlannedWeek.addDays("2026-12-07", -7 * $0) }
        let threeAWeek = weeks.flatMap { [ $0, PlannedWeek.addDays($0, 2), PlannedWeek.addDays($0, 4) ] }
        XCTAssertEqual(PlanIntake.typicalDays(sessionDays: threeAWeek, today: today), 3)
        XCTAssertNil(PlanIntake.typicalDays(sessionDays: Array(threeAWeek.prefix(6)), today: today))
    }

    func testDetailedKeepsEverythingTheOldScreenAsked() {
        let detailed = Set(PlanIntake.levers(detailed: true))
        for lever in [PlanIntake.Lever.days, .minutes, .goal, .place, .experience, .emphasis, .block, .weightStep,
                      .ifThen, .date] {
            XCTAssertTrue(detailed.contains(lever), "\(lever)")
        }
        XCTAssertLessThan(PlanIntake.levers(detailed: false).count, detailed.count)
    }

    func testAPlaceUsesItsSavedEquipmentFirst() {
        XCTAssertEqual(PlanIntake.equipment(for: .gym, profiles: EquipmentProfiles()), [])
        XCTAssertTrue(PlanIntake.equipment(for: .home, profiles: EquipmentProfiles()).contains("dumbbell"))
        var saved = EquipmentProfiles()
        saved.saved["home"] = ["kettlebell"]
        XCTAssertEqual(PlanIntake.equipment(for: .home, profiles: saved), ["kettlebell"])
    }
}
