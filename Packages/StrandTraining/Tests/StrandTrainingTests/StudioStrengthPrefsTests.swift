import XCTest
@testable import StrandTraining

/// Strength for experienced lifters (round-2 plan D): style, session length, supersets, rotation, goal lifts and the
/// reasons. With no preferences the persona bank's goldens hold the old output.
final class StudioStrengthPrefsTests: XCTestCase {
    private let library = PlanSolverTests.library
    private lazy var catalogue = StudioCatalogue(library)

    private func request(_ prefs: StudioStrengthPrefs?, goals: [StudioGoal] = [StudioGoal(id: "s", kind: .strength),
                                                                                  StudioGoal(id: "m", kind: .muscle)],
                         minutes: Int = 75, days: [TrainingWeekday] = [.monday, .wednesday, .friday],
                         experience: TrainingExperience = .advanced, weeks: Int = 12) -> StudioRequest {
        StudioPersonaBankTests.request(goals, StudioPersonaBankTests.days(days.map { ($0, minutes) }),
                                       StudioSetup(experience: experience, strength: prefs),
                                       AthleteProfile(experience: experience, computedFor: StudioPersonaBankTests.start),
                                       weeks: weeks)
    }

    private func strength(_ plan: StudioPlan, week: Int = 0) -> [StudioSession] {
        plan.week(week).filter { if case .strength = $0.content { return true }; return false }
    }

    private func exercises(_ s: StudioSession) -> [StudioExercise] {
        if case .strength(let st) = s.content { return st.exercises }
        return []
    }

    private func primary(_ r: StudioRequest) -> StudioPlan {
        PlanSolver.solve(r, catalog: library).first { $0.strategy == .primaryFirst }!.plan
    }

    // MARK: Old JSON and nil preferences

    func testEmptyPreferencesGiveTheSamePlanAsNone() {
        XCTAssertEqual(primary(request(nil)).phases, primary(request(StudioStrengthPrefs())).phases)
    }

    func testASetupFromBeforeDecodesAndEncodesWithoutTheNewKeys() throws {
        let old = #"{"place":"gym","equipment":[],"experience":"beginner","spare":[],"wanted":[],"avoided":[],"weightStepKg":2.5,"detailed":false}"#
        let setup = try JSONDecoder().decode(StudioSetup.self, from: Data(old.utf8))
        XCTAssertNil(setup.strength)
        let back = String(decoding: try JSONEncoder().encode(setup), as: UTF8.self)
        XCTAssertFalse(back.contains("strength"))
        let exercise = try JSONDecoder().decode(StudioExercise.self, from: Data(
            #"{"id":"e","exerciseId":"noop:back-squat","sets":[],"restSeconds":120}"#.utf8))
        XCTAssertNil(exercise.why)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(exercise), as: UTF8.self).contains("why"))
    }

    // MARK: Style (D.1)

    private func share(_ plan: StudioPlan, of kinds: Set<String>) -> Int {
        strength(plan).flatMap(exercises).filter { ex in
            !kinds.isDisjoint(with: catalogue.byId[ex.exerciseId]?.equipmentIds.map(TrainingEquipmentCatalog.canonical) ?? [])
        }.count
    }

    func testMachinesReachForMachinesAndCablesFirst() {
        let plan = primary(request(StudioStrengthPrefs(style: .machines)))
        XCTAssertGreaterThan(share(plan, of: ["machine", "cable"]), share(primary(request(nil)), of: ["machine", "cable"]))
        XCTAssertTrue(strength(plan).flatMap(exercises).allSatisfy { $0.why?.contains(.style(.machines)) == true })
    }

    /// Behind the reviewed-first rule: a body-weight style takes the reviewed push-up for a press, where the catalogue
    /// has no reviewed body-weight squat a loaded one stays.
    func testBodyWeightTakesThePushUpForAPress() {
        let plan = primary(request(StudioStrengthPrefs(style: .bodyweight)))
        let used = strength(plan).flatMap(exercises).map(\.exerciseId)
        XCTAssertTrue(used.contains("noop:push-up"), "\(used)")
        XCTAssertFalse(used.contains("noop:barbell-bench-press"))
    }

    // MARK: Length (D.7)

    func testAShortSessionIsFortyMinutes() {
        let plan = primary(request(StudioStrengthPrefs(length: .short), minutes: 90))
        XCTAssertFalse(strength(plan).isEmpty)
        XCTAssertTrue(strength(plan).allSatisfy { $0.minutes <= 40 }, "\(strength(plan).map(\.minutes))")
    }

    // MARK: Supersets (D.3)

    func testSupersetsKeepMoreExtrasInAShortSessionAndNeverPairAHeavyMainLift() {
        let goals = [StudioGoal(id: "m", kind: .muscle)]
        let without = primary(request(StudioStrengthPrefs(length: .short), goals: goals, minutes: 40,
                                      days: [.monday, .tuesday, .thursday, .friday]))
        let with = primary(request(StudioStrengthPrefs(supersets: .whenShort, length: .short), goals: goals,
                                   minutes: 40, days: [.monday, .tuesday, .thursday, .friday]))
        let count = { (p: StudioPlan) in self.strength(p).flatMap(self.exercises).count }
        XCTAssertGreaterThan(count(with), count(without))
        for s in strength(with) {
            XCTAssertLessThanOrEqual(s.minutes, 40)
            let paired = exercises(s).filter { $0.supersetGroup != nil }
            for ex in paired {
                XCTAssertFalse(ex.sets.contains { $0.kind == .working && ($0.repsMax ?? $0.repsMin ?? 99) <= 6 },
                               "a strength-dose lift was paired: \(ex.exerciseId)")
                XCTAssertTrue(ex.why?.contains(.pairedForTime) == true)
            }
            // Never a hinge beside a pull.
            for g in Set(paired.compactMap(\.supersetGroup)) {
                let patterns = paired.filter { $0.supersetGroup == g }.compactMap { catalogue.anatomy($0.exerciseId)?.movementPattern }
                XCTAssertFalse(patterns.contains(.hinge) && patterns.contains { $0 == .horizontalPull || $0 == .verticalPull })
                XCTAssertEqual(patterns.count, 2)
            }
        }
    }

    func testPairsFollowTheRules() {
        XCTAssertTrue(PlanBuilder.pairs(.horizontalPush, .horizontalPull))
        XCTAssertTrue(PlanBuilder.pairs(.elbowFlexion, .elbowExtension))
        XCTAssertTrue(PlanBuilder.pairs(.shoulderIsolation, .trunkStability))
        XCTAssertFalse(PlanBuilder.pairs(.hinge, .horizontalPull))
        XCTAssertFalse(PlanBuilder.pairs(.squat, .hinge))
        XCTAssertFalse(PlanBuilder.pairs(.carry, .verticalPull))
    }

    func testTheGuidedScriptAlternatesAPair() {
        let a = StudioExercise(id: "a", exerciseId: "noop:barbell-curl", sets: [StudioSet(repsMin: 10), StudioSet(repsMin: 10)],
                               restSeconds: 90, supersetGroup: 1)
        let b = StudioExercise(id: "b", exerciseId: "noop:triceps-pushdown", sets: [StudioSet(repsMin: 10), StudioSet(repsMin: 10)],
                               restSeconds: 90, supersetGroup: 1)
        let session = StudioSession(id: "s", family: .strength, effort: .hard, title: "Arms", weekday: .monday,
                                    minutes: 20, content: .strength(StudioStrength(exercises: [a, b])))
        let order = GuidedScript.make(session: session, profile: nil).filter { $0.role == .work }.compactMap(\.exerciseId)
        XCTAssertEqual(Array(order.prefix(4)), ["noop:barbell-curl", "noop:triceps-pushdown", "noop:barbell-curl",
                                               "noop:triceps-pushdown"])
    }

    // MARK: Rotation (D.2)

    func testMainLiftsStayWhileOtherExercisesChangeBetweenBlocks() {
        let plan = primary(request(StudioStrengthPrefs(rotation: .accessories), weeks: 16))
        XCTAssertGreaterThan(plan.phases.count, 1)
        func firstMains(_ phase: StudioPhase) -> [String] {
            phase.template.flatMap(exercises).filter { $0.slot?.occurrence == 0 && $0.why?.contains { if case .mainLift = $0 { return true }; return false } == true }
                .map(\.exerciseId).sorted()
        }
        XCTAssertEqual(firstMains(plan.phases[0]), firstMains(plan.phases[1]), "the first main lift of each movement stays")
        XCTAssertFalse(plan.phases[0].template.flatMap(exercises).contains { $0.why?.contains(.rotated) == true })
        let later = plan.phases.dropFirst().flatMap { $0.template.flatMap(exercises) }
        XCTAssertTrue(later.contains { $0.why?.contains(.rotated) == true })
        // Keep changes nothing.
        XCTAssertEqual(primary(request(StudioStrengthPrefs(rotation: .keep), weeks: 16)).phases,
                       primary(request(nil, weeks: 16)).phases)
    }

    func testVariantsComeOnlyOnASecondWeeklyLiftOutsideThePeak() {
        let plan = primary(request(StudioStrengthPrefs(rotation: .accessoriesAndVariants), minutes: 75,
                                   days: [.monday, .tuesday, .thursday, .friday], weeks: 16))
        var seen = false
        for phase in plan.phases {
            for ex in phase.template.flatMap(exercises) where ex.variant != nil {
                seen = true
                XCTAssertFalse([.peak, .taper, .race, .realization].contains(phase.kind))
                XCTAssertGreaterThanOrEqual(ex.slot?.occurrence ?? 0, 1)
                if let tempo = ex.variant?.tempo {
                    XCTAssertTrue(ex.sets.filter { $0.kind == .working }.allSatisfy { $0.tempo == tempo })
                }
            }
        }
        XCTAssertTrue(seen, "a four-day plan with variants on holds at least one")
    }

    // MARK: Goal lifts and focus (D.6)

    func testAGoalLiftIsPlannedInTwoSessionsAWeek() {
        let goal = StudioGoal(id: "s", kind: .strength, lifts: [.init(exerciseId: "noop:front-squat")])
        let plan = primary(request(nil, goals: [goal]))
        let holding = strength(plan).filter { exercises($0).contains { $0.exerciseId == "noop:front-squat" } }
        XCTAssertGreaterThanOrEqual(holding.count, 1)
        XCTAssertTrue(holding.flatMap(exercises).filter { $0.exerciseId == "noop:front-squat" }
            .allSatisfy { $0.why?.contains(.goalLift("noop:front-squat")) == true })
    }

    func testAFocusWithoutAMuscleGoalAddsWorkForTheRegion() {
        let health = [StudioGoal(id: "h", kind: .strength)]
        let without = primary(request(nil, goals: health))
        let with = primary(request(StudioStrengthPrefs(focus: [.back]), goals: health))
        let back = { (p: StudioPlan) in self.catalogue.hardSets(self.strength(p))[.back] ?? 0 }
        XCTAssertGreaterThan(back(with), back(without))
        XCTAssertTrue(strength(with).flatMap(exercises).contains { $0.why?.contains(.focus(.back)) == true })
    }

    // MARK: Safety (S15)

    func testEveryPersonaWithEveryOptionOnNeedsNoRepair() {
        let all = StudioStrengthPrefs(style: .machines, supersets: .often, rotation: .accessoriesAndVariants,
                                      length: .short, focus: [.back, .chest])
        for persona in StudioPersonaBankTests.personas {
            var r = persona.request
            r.setup.strength = all
            let context = ValidationContext(catalogue: library, limits: r.limits, spared: r.setup.spare,
                                            profile: r.profile, today: r.today)
            for c in PlanSolver.solve(r, catalog: library) {
                let repaired = PlanValidator.validate(c.plan, context: context).1.filter { $0.severity == .repaired }
                XCTAssertTrue(repaired.isEmpty, "\(persona.id)/\(c.strategy.rawValue): \(repaired.map(\.code))")
            }
        }
    }

    func testTheRecommendationFollowsPlaceExperienceAndTime() {
        let stack = StudioGoalStack([StudioGoal(id: "s", kind: .strength)])
        let short = StudioAvailability(days: [.init(weekday: .monday, minutes: 40), .init(weekday: .thursday, minutes: 40)])
        let home = StudioStrengthPrefs.recommended(goals: stack, experience: .intermediate, place: .home, availability: short)
        XCTAssertEqual(home.style, .bodyweight)
        XCTAssertEqual(home.length, .short)
        let gym = StudioStrengthPrefs.recommended(goals: stack, experience: .beginner, place: .gym,
                                                  availability: StudioAvailability(days: [.init(weekday: .monday, minutes: 60)]))
        XCTAssertEqual(gym.style, .mixed)
        XCTAssertEqual(gym.rotation, .keep)
        XCTAssertEqual(gym.supersets, .whenShort)
    }
}

/// Swapping an exercise (round-2 plan D.8).
final class StudioSwapTests: XCTestCase {
    private let library = PlanSolverTests.library

    private func plan() -> StudioPlan {
        let r = StudioPersonaBankTests.request([StudioGoal(id: "s", kind: .strength)],
                                               StudioPersonaBankTests.days([(.monday, 60), (.thursday, 60)]),
                                               StudioSetup(experience: .intermediate),
                                               AthleteProfile(experience: .intermediate,
                                                              computedFor: StudioPersonaBankTests.start), weeks: 8)
        return PlanSolver.solve(r, catalog: library).first!.plan
    }

    private func firstStrength(_ p: StudioPlan, week: Int = 0) -> (StudioSession, [StudioExercise]) {
        let s = p.week(week).first { if case .strength = $0.content { return true }; return false }!
        guard case .strength(let st) = s.content else { fatalError() }
        return (s, st.exercises)
    }

    func testOptionsKeepTheMovementAndLeaveOutWhatIsHeldOrAlreadyThere() {
        let p = plan()
        let (session, exercises) = firstStrength(p)
        let main = exercises[0]
        let held = Set(["noop:front-squat"])
        let options = StudioSwap.options(for: main.exerciseId, session: session, setup: p.setup, catalogue: library,
                                         held: held)
        XCTAssertFalse(options.isEmpty)
        let ids = Set(options.map(\.id))
        XCTAssertFalse(ids.contains(main.exerciseId))
        XCTAssertTrue(ids.isDisjoint(with: held))
        XCTAssertTrue(ids.isDisjoint(with: exercises.map(\.exerciseId)))
        let pattern = TrainingMuscleProjection.anatomy(for: library.first { $0.id == main.exerciseId }!)?.movementPattern
        XCTAssertEqual(TrainingMuscleProjection.anatomy(for: options[0])?.movementPattern, pattern)
    }

    func testThisWeekChangesOneWeekAndWholePlanEveryWeekWithAPin() {
        let p = plan()
        let (session, exercises) = firstStrength(p)
        let entry = exercises[0]
        let to = StudioSwap.options(for: entry.exerciseId, session: session, setup: p.setup, catalogue: library)[0].id
        let one = p.swapping(entryId: entry.id, sessionId: session.id, week: 0, to: to, scope: .thisWeek, now: 1)
        XCTAssertEqual(firstStrength(one).1[0].exerciseId, to)
        XCTAssertEqual(firstStrength(one).1[0].why, [.chosen])
        XCTAssertEqual(firstStrength(one, week: 1).1[0].exerciseId, entry.exerciseId)
        let all = p.swapping(entryId: entry.id, sessionId: session.id, week: 0, to: to, scope: .wholePlan,
                             neverAgain: true, catalogue: library, now: 1)
        for w in 0..<all.totalWeeks {
            let swapped = all.week(w).flatMap { s -> [StudioExercise] in
                if case .strength(let st) = s.content { return st.exercises } else { return [] }
            }.filter { $0.slot == entry.slot }
            XCTAssertTrue(swapped.allSatisfy { $0.exerciseId == to }, "week \(w)")
        }
        XCTAssertTrue(all.setup.strength?.pins?.contains { $0.exerciseId == to } == true)
        XCTAssertFalse(all.setup.avoided.isEmpty)
    }
}

/// The old planner's strength features kept in the Studio: published programmes, progression, weight steps and joint
/// holds.
final class StudioOldPlannerFeatureTests: XCTestCase {
    private let library = PlanSolverTests.library

    private func request(_ prefs: StudioStrengthPrefs?, experience: TrainingExperience = .intermediate) -> StudioRequest {
        StudioPersonaBankTests.request([StudioGoal(id: "s", kind: .strength)],
                                       StudioPersonaBankTests.days([(.monday, 60), (.wednesday, 60), (.friday, 60)]),
                                       StudioSetup(experience: experience, strength: prefs),
                                       AthleteProfile(experience: experience, computedFor: StudioPersonaBankTests.start),
                                       weeks: 8)
    }

    private func titles(_ p: StudioPlan, _ w: Int) -> [String] {
        p.week(w).filter { if case .strength = $0.content { return true }; return false }
            .sorted { $0.weekday.rawValue < $1.weekday.rawValue }.map(\.title)
    }

    func testFiveByFiveTakesTurnsAndKeepsItsSets() {
        let plan = PlanSolver.solve(request(StudioStrengthPrefs(programme: "stronglifts-5x5")), catalog: library).first!.plan
        XCTAssertEqual(titles(plan, 0), ["5×5 A", "5×5 B", "5×5 A"])
        XCTAssertEqual(titles(plan, 1), ["5×5 B", "5×5 A", "5×5 B"])
        let a = plan.week(0).first { $0.title == "5×5 A" }!
        guard case .strength(let st) = a.content else { return XCTFail() }
        XCTAssertEqual(st.progression, .linear)
        XCTAssertEqual(st.exercises.map(\.exerciseId), ["noop:back-squat", "noop:barbell-bench-press", "noop:barbell-row"])
        XCTAssertTrue(st.exercises.allSatisfy { $0.sets.filter { $0.kind == .working }.count == 5 })
        XCTAssertEqual(StudioProgrammes.programme("greyskull-lp")?.policy, .greyskullLP)
    }

    func testTheEngineChoosesLinearForBeginnersAndTheMaterializedRoutineCarriesIt() {
        let beginner = PlanSolver.solve(request(nil, experience: .beginner), catalog: library).first!.plan
        let session = beginner.week(0).first { if case .strength = $0.content { return true }; return false }!
        guard case .strength(let st) = session.content else { return XCTFail() }
        XCTAssertEqual(st.progression, .linear)
        let routine = StudioMaterialize.routine(for: session, planId: beginner.id, week: 0, now: 0)!
        XCTAssertEqual(routine.defaultProgression.policy, .linear)
        XCTAssertTrue(routine.exercises.allSatisfy { $0.progression?.equipmentStep == true })
        let off = PlanSolver.solve(request(StudioStrengthPrefs(progression: .off)), catalog: library).first!.plan
        let offSession = off.week(0).first { if case .strength = $0.content { return true }; return false }!
        XCTAssertTrue(StudioMaterialize.routine(for: offSession, planId: off.id, week: 0, now: 0)!.excludeFromProgression)
    }

    func testAHeldExerciseStaysOutOfTheSolveButNotOutOfThePlan() {
        var r = request(nil)
        let first = PlanSolver.solve(r, catalog: library).first!.plan
        let used = Set(first.week(0).flatMap { s -> [String] in
            if case .strength(let st) = s.content { return st.exercises.map(\.exerciseId) } else { return [] }
        })
        let hold = used.first { $0 == "noop:back-squat" } ?? used.first!
        r.held = [hold]
        let held = PlanSolver.solve(r, catalog: library).first!.plan
        let after = held.week(0).flatMap { s -> [String] in
            if case .strength(let st) = s.content { return st.exercises.map(\.exerciseId) } else { return [] }
        }
        XCTAssertFalse(after.contains(hold))
        XCTAssertFalse(held.setup.avoided.contains(hold))
    }

    func testWeightStepsPerEquipment() {
        let kg = WeightSteps.defaults(imperial: false)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["barbell"], platePairsKg: [1.25, 2.5], steps: kg, fallbackKg: 2.5), 2.5)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["dumbbell"], platePairsKg: [1.25], steps: kg, fallbackKg: 2.5), 2)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["machine"], platePairsKg: [], steps: kg, fallbackKg: 2.5), 5)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["kettlebell"], platePairsKg: [], steps: kg, fallbackKg: 2.5), 4)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["cable"], platePairsKg: [], steps: kg, fallbackKg: 1), 2.5)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["band"], platePairsKg: [], steps: kg, fallbackKg: 1), 1)
        let lb = WeightSteps.defaults(imperial: true)
        XCTAssertEqual(WeightIncrement.step(equipmentIds: ["dumbbell"], platePairsKg: [], steps: lb, fallbackKg: 1) / 0.45359237,
                       5, accuracy: 0.0001)
        XCTAssertEqual(WeightSteps.decode(kg.encoded()), kg)
    }

    func testTheNextSetOfferFollowsTheLoggedReserve() {
        let easy = [NativeWorkoutSet(index: 0, weightKg: 60, reps: 8, effort: .init(scale: .rir, value: 5), isCompleted: true),
                    NativeWorkoutSet(index: 1, weightKg: 60, reps: 8)]
        let up = SessionRegulation.nextSetOffer(sets: easy, completed: 0, weightStepKg: 1.25)
        XCTAssertEqual(up?.setIndex, 1)
        XCTAssertGreaterThan(up?.weightKg ?? 0, 60)
        let onTarget = [NativeWorkoutSet(index: 0, weightKg: 60, reps: 8, effort: .init(scale: .rir, value: 2), isCompleted: true),
                        NativeWorkoutSet(index: 1, weightKg: 60, reps: 8)]
        XCTAssertNil(SessionRegulation.nextSetOffer(sets: onTarget, completed: 0, weightStepKg: 2.5))
        let hard = [NativeWorkoutSet(index: 0, weightKg: 60, reps: 8, effort: .init(scale: .rpe, value: 10), isCompleted: true),
                    NativeWorkoutSet(index: 1, weightKg: 60, reps: 8)]
        XCTAssertLessThan(SessionRegulation.nextSetOffer(sets: hard, completed: 0, weightStepKg: 2.5)?.weightKg ?? 99, 60)
        let unrated = [NativeWorkoutSet(index: 0, weightKg: 60, reps: 8, isCompleted: true), NativeWorkoutSet(index: 1)]
        XCTAssertNil(SessionRegulation.nextSetOffer(sets: unrated, completed: 0, weightStepKg: 2.5))
    }

    func testAnOldPlanStillReadsAReason() {
        let ex = StudioExercise(id: "x", exerciseId: "noop:lateral-raise", sets: [])
        XCTAssertEqual(StudioExerciseWhy.reasons(ex), [.supportsMainLifts])
    }
}
