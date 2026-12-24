import XCTest
@testable import StrandCore
import StrandTraining

/// The coach's door into the Training Studio: its JSON becomes the engine's types and the engine's answers come back
/// as small, valid JSON.
final class StudioCoachBridgeTests: XCTestCase {

    private let catalog = TrainingStarterCatalog.exercises
    private let defaults = StudioCoachBridge.Defaults(today: "2026-12-10", weekStart: .monday,
                                                      experience: .intermediate)

    private func object(_ json: String, file: StaticString = #filePath, line: UInt = #line) -> [String: Any] {
        switch StudioCoachBridge.object(json: json) {
        case .success(let o): return o
        case .failure(let e): XCTFail(e.description, file: file, line: line); return [:]
        }
    }

    private func parsed(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> [String: Any] {
        let any = try? JSONSerialization.jsonObject(with: Data(text.utf8))
        XCTAssertNotNil(any as? [String: Any], "not a JSON object: \(text.prefix(300))", file: file, line: line)
        return any as? [String: Any] ?? [:]
    }

    /// A half-marathon season with a strength goal and a mobility goal, written the way the coach writes it: two
    /// phases with week templates, a race week override, strength with a superset and tempo, intervals as a repeat,
    /// a long run and mobility drills.
    private let fullPlan = """
    {
      "title": "Half marathon and a stronger squat",
      "start_day": "2026-12-14",
      "periodization": "polarized",
      "goals": [
        {"id": "race", "kind": "race", "due_day": "2027-02-07", "sport_family": "running", "distance_km": 21.1,
         "target_time": "1:55:00"},
        {"id": "squat", "kind": "strength", "lifts": [{"exercise_id": "noop:back-squat", "target_kg": 100}]},
        {"id": "move", "kind": "mobility"}
      ],
      "days": [
        {"weekday": "monday", "minutes": 70, "start": "18:00"},
        {"weekday": "tuesday", "minutes": 60},
        {"weekday": "thursday", "minutes": 60},
        {"weekday": "friday", "minutes": 30},
        {"weekday": "saturday", "minutes": 120}
      ],
      "place": "gym",
      "experience": "intermediate",
      "coach_notes": "Polarised running, one heavy day well away from the long run.",
      "critiques": [{"wish": "Squat on Friday", "recommendation": "Squat on Monday",
                     "why": "Heavy legs the day before the long run cost the long run."}],
      "phases": [
        {"kind": "base", "weeks": 4, "growth": {"endurance_step": 0.08, "lighter_every": 4},
         "sessions": [
          {"weekday": "monday", "title": "Lower and pull", "serves": ["squat"], "exercises": [
             {"exercise_id": "noop:back-squat", "sets": 4, "warmup_sets": 2, "reps": 5, "rir": 2, "rest_s": 180},
             {"exercise_id": "noop:romanian-deadlift", "sets": 3, "reps": "6-8", "rir": 2, "tempo": "3-1-1-0", "rest": "2:00"},
             {"exercise_id": "noop:pull-up", "sets": [{"reps": 6, "rir": 2}, {"reps": 6, "rir": 2}, {"kind": "amrap"}],
              "superset": 1, "rest_s": 90},
             {"exercise_id": "noop:plank", "sets": 3, "duration_s": 45, "superset": 1, "rest_s": 60}
          ]},
          {"weekday": "tuesday", "title": "Intervals", "family": "running", "key": true, "serves": ["race"], "steps": [
             {"role": "warmup", "minutes": 12, "target": "easy"},
             {"repeats": 5, "steps": [
                {"role": "work", "seconds": 180, "target": {"effort": "hard"}},
                {"role": "recover", "seconds": 120, "target": "recovery"}
             ]},
             {"role": "cooldown", "minutes": 10, "target": {"zone": 1}}
          ]},
          {"weekday": "thursday", "title": "Easy run", "family": "running", "minutes": 45, "effort": "easy",
           "serves": ["race"]},
          {"weekday": "friday", "title": "Hips and back", "serves": ["move"], "drills": [
             {"key": "hip-90-90", "seconds": 60, "per_side": true, "rounds": 2},
             {"key": "thoracic-rotation", "seconds": 45, "per_side": true},
             {"exercise_id": "noop:plank", "seconds": 40, "rounds": 2}
          ]},
          {"weekday": "saturday", "title": "Long run", "family": "running", "key": true, "serves": ["race"], "steps": [
             {"role": "steady", "minutes": 70, "target": {"pace": ["6:00", "6:30"]}}
          ]}
        ]},
        {"kind": "taper", "weeks": 4,
         "sessions": [
          {"weekday": "tuesday", "title": "Race pace", "family": "running", "key": true, "steps": [
             {"role": "warmup", "minutes": 10, "target": "easy"},
             {"role": "work", "km": 5, "target": {"pace": ["5:25", "5:30"]}},
             {"role": "cooldown", "minutes": 10, "target": "easy"}
          ]},
          {"weekday": "thursday", "family": "running", "minutes": 40, "effort": "easy"},
          {"weekday": "saturday", "family": "running", "minutes": 60, "effort": "easy", "key": true}
        ]}
      ],
      "overrides": [
        {"week": 8, "sessions": [
          {"weekday": "tuesday", "family": "running", "minutes": 30, "effort": "easy"},
          {"weekday": "sunday", "title": "Half marathon", "family": "running", "race": true, "serves": ["race"],
           "steps": [{"role": "work", "meters": 21097, "target": {"effort": "threshold"}}]}
        ]}
      ]
    }
    """

    private func decodedFullPlan() -> StudioPlan? {
        switch StudioCoachBridge.decodePlan(object(fullPlan), catalog: catalog, defaults: defaults, origin: .coach,
                                            now: 1_000) {
        case .success(let d): return d.value
        case .failure(let e): XCTFail(e.description); return nil
        }
    }

    // MARK: Decoding a whole plan

    func testHandWrittenPlanDecodesAndPassesTheValidatorWithoutABlock() throws {
        let plan = try XCTUnwrap(decodedFullPlan())
        XCTAssertEqual(plan.origin, .coach)
        XCTAssertEqual(plan.startDay, "2026-12-14")
        XCTAssertEqual(plan.totalWeeks, 8)
        XCTAssertEqual(plan.goals.goals.map(\.id), ["race", "squat", "move"])
        XCTAssertEqual(plan.goals.goals[0].distanceM, 21_100)
        XCTAssertEqual(plan.goals.goals[0].targetTimeS, 6_900)
        XCTAssertEqual(plan.critiques.count, 1)
        XCTAssertEqual(plan.availability.days.first?.preferredStart, 18 * 60)

        let monday = try XCTUnwrap(plan.phases[0].template.first { $0.weekday == .monday })
        guard case .strength(let st) = monday.content else { return XCTFail("monday is not strength") }
        XCTAssertEqual(st.exercises.map(\.exerciseId),
                       ["noop:back-squat", "noop:romanian-deadlift", "noop:pull-up", "noop:plank"])
        XCTAssertEqual(st.exercises[0].sets.filter { $0.kind == .warmup }.count, 2)
        XCTAssertEqual(st.exercises[0].sets.filter { $0.kind == .working }.count, 4)
        XCTAssertEqual(st.exercises[1].sets.first?.repsMin, 6)
        XCTAssertEqual(st.exercises[1].sets.first?.repsMax, 8)
        XCTAssertEqual(st.exercises[1].sets.first?.tempo, "3-1-1-0")
        XCTAssertEqual(st.exercises[1].restSeconds, 120)
        XCTAssertEqual(st.exercises[2].sets.last?.kind, .amrap)
        XCTAssertEqual(st.exercises[3].supersetGroup, 1)
        XCTAssertEqual(monday.family, .strength)

        let intervals = try XCTUnwrap(plan.phases[0].template.first { $0.weekday == .tuesday })
        guard case .endurance(let e) = intervals.content else { return XCTFail("tuesday is not endurance") }
        XCTAssertEqual(e.steps[1].repeats, 5)
        XCTAssertEqual(e.steps[1].children.count, 2)
        XCTAssertEqual(intervals.effort, .hard, "the hardest work step sets the session's effort")
        XCTAssertEqual(intervals.minutes, 12 + 25 + 10)
        XCTAssertTrue(intervals.isKey)

        let friday = try XCTUnwrap(plan.phases[0].template.first { $0.weekday == .friday })
        guard case .mobility(let drills) = friday.content else { return XCTFail("friday is not mobility") }
        XCTAssertEqual(drills.count, 3)
        XCTAssertEqual(drills[0].key, "hip-90-90")
        XCTAssertTrue(drills[0].perSide)
        XCTAssertEqual(drills[2].exerciseId, "noop:plank")

        let race = try XCTUnwrap(plan.week(7).first { $0.isRace })
        XCTAssertEqual(race.weekday, .sunday)
        XCTAssertEqual(plan.datedWeek(7).first { $0.session.isRace }?.day, "2027-02-07")

        let context = ValidationContext(catalogue: catalog, profile: AthleteProfile(computedFor: defaults.today),
                                        today: defaults.today)
        let (checked, findings) = PlanValidator.validate(plan, context: context)
        XCTAssertFalse(findings.contains { $0.severity == .blocking }, "\(findings)")
        XCTAssertFalse(findings.contains { $0.code == .unknownExercise }, "\(findings)")
        guard case .strength(let after)? = checked.phases[0].template.first(where: { $0.weekday == .monday })?.content else {
            return XCTFail("the strength day did not survive validation")
        }
        XCTAssertTrue(after.exercises.contains { $0.exerciseId == "noop:back-squat" })

        let audit = PlanAudit.audit(checked, context: context)
        let review = StudioCoachBridge.renderReview(plan: checked, findings: findings, audit: audit, status: "draft",
                                                    today: defaults.today, titles: StudioCoachBridge.titles(catalog))
        let json = parsed(review)
        XCTAssertNotNil(json["plan"])
        XCTAssertNotNil(json["audit"])
        XCTAssertLessThan(review.count, 16_000, "the review grew to \(review.count) characters")
        XCTAssertTrue(review.contains("Back Squat [noop:back-squat] 4x5 RIR2 +2 warm-up rest 3:00"), review)
        XCTAssertTrue(review.contains("5x(work 3 min hard, recover 2 min recovery)"), review)
    }

    func testPlanWithoutDaysTakesThemFromItsFirstPhase() throws {
        var o = object(fullPlan)
        o["days"] = nil
        guard case .success(let d) = StudioCoachBridge.decodePlan(o, catalog: catalog, defaults: defaults,
                                                                  origin: .imported, now: 1) else {
            return XCTFail("rejected")
        }
        XCTAssertEqual(d.value.availability.days.map(\.weekday), [.monday, .tuesday, .thursday, .friday, .saturday])
        XCTAssertTrue(d.notes.contains { $0.hasPrefix("days:") })
        XCTAssertTrue(d.value.phases[0].template.allSatisfy { $0.reasons.contains(.keptFromImport) })
    }

    func testStartDayIsMovedToTheWeekStart() throws {
        var o = object(fullPlan)
        o["start_day"] = "2026-12-16"
        guard case .success(let d) = StudioCoachBridge.decodePlan(o, catalog: catalog, defaults: defaults,
                                                                  origin: .coach, now: 1) else {
            return XCTFail("rejected")
        }
        XCTAssertEqual(d.value.startDay, "2026-12-21")
        XCTAssertTrue(d.notes.contains { $0.contains("start_day") })
    }

    func testTheStatedRunningStartReachesThePlanSetup() throws {
        var o = object(fullPlan)
        o["longest_run_minutes"] = 45
        o["weekly_run_minutes"] = 120
        guard case .success(let d) = StudioCoachBridge.decodePlan(o, catalog: catalog, defaults: defaults,
                                                                  origin: .coach, now: 1) else {
            return XCTFail("rejected")
        }
        XCTAssertEqual(d.value.setup.statedLongestRunMinutes, 45)
        XCTAssertEqual(d.value.setup.statedWeeklyRunMinutes, 120)
    }

    // MARK: Strict ids and fixed options

    func testAnInventedExerciseIdIsReportedNotKept() {
        let text = fullPlan.replacingOccurrences(of: "noop:romanian-deadlift", with: "noop:quantum-deadlift")
        switch StudioCoachBridge.decodePlan(object(text), catalog: catalog, defaults: defaults, origin: .coach, now: 1) {
        case .success: XCTFail("an invented id was kept")
        case .failure(let e):
            XCTAssertEqual(e.problems.count, 1, e.description)
            XCTAssertTrue(e.problems[0].contains("noop:quantum-deadlift"), e.description)
            XCTAssertTrue(e.problems[0].contains("find_exercises"), e.description)
            XCTAssertTrue(e.problems[0].hasPrefix("phases[0].sessions[0].exercises[1].exercise_id"), e.description)
        }
    }

    func testMalformedInputReturnsAnErrorString() {
        guard case .failure(let notJSON) = StudioCoachBridge.object(json: "{goals: [") else {
            return XCTFail("broken JSON was accepted")
        }
        XCTAssertFalse(notJSON.description.isEmpty)

        let bad = """
        {"goals": [{"kind": "marathon"}, "a goal"], "days": [{"weekday": "funday", "minutes": 60}],
         "phases": [{"kind": "base", "weeks": "many", "sessions": [{"weekday": "monday", "steps": [{"role": "work"}]}]}],
         "place": "moon"}
        """
        switch StudioCoachBridge.decodePlan(object(bad), catalog: catalog, defaults: defaults, origin: .coach, now: 1) {
        case .success: XCTFail("malformed input was accepted")
        case .failure(let e):
            let text = e.description
            XCTAssertTrue(text.contains("goals[0].kind: unknown value \"marathon\""), text)
            XCTAssertTrue(text.contains("race"), "the allowed values are listed: \(text)")
            XCTAssertTrue(text.contains("goals[1]: expected an object"), text)
            XCTAssertTrue(text.contains("days[0].weekday"), text)
            XCTAssertTrue(text.contains("phases[0].weeks"), text)
            XCTAssertTrue(text.contains("phases[0].sessions[0].steps[0]"), text)
            XCTAssertTrue(text.contains("place: unknown value \"moon\""), text)
        }

        // Wrong shapes everywhere: still an error, never a crash.
        for raw in [["goals": "race"], ["goals": [[:]], "phases": 3], ["goals": [["kind": "health"]], "phases": [[Any]()]]] as [[String: Any]] {
            guard case .failure = StudioCoachBridge.decodePlan(raw, catalog: catalog, defaults: defaults,
                                                               origin: .coach, now: 1) else {
                return XCTFail("accepted \(raw)")
            }
        }
    }

    // MARK: Requests and the solver

    private let requestJSON = """
    {"goals": [{"kind": "race", "due_day": "2027-04-11", "sport_family": "run", "distance_m": 21097},
               {"kind": "muscle", "regions": ["back", "arms"]}],
     "days": [{"weekday": "mon", "minutes": 60}, {"weekday": 3, "minutes": 60}, {"weekday": "fri", "minutes": 45},
              {"weekday": "sat", "minutes": 100}],
     "fixed": [{"weekday": "thursday", "title": "Football", "minutes": 90, "effort": "hard"}],
     "spare": ["knee"], "weeks": 12}
    """

    func testRequestDecodesWithTheWearersDefaults() throws {
        let result = StudioCoachBridge.decodeRequest(object(requestJSON), catalog: catalog, defaults: defaults,
                                                     profile: AthleteProfile(computedFor: defaults.today),
                                                     limits: PlanLimits())
        guard case .success(let d) = result else { return XCTFail("rejected") }
        let r = d.value
        XCTAssertEqual(r.goals.goals.map(\.id), ["g1", "g2"])
        XCTAssertEqual(r.goals.goals[0].family, .running)
        XCTAssertEqual(r.availability.days.map(\.weekday), [.monday, .wednesday, .friday, .saturday])
        XCTAssertEqual(r.availability.fixed.first?.content, .fixed)
        XCTAssertEqual(r.availability.fixed.first?.effort, .hard)
        XCTAssertEqual(r.setup.spare, [.knee])
        XCTAssertEqual(r.setup.experience, .intermediate, "the wearer's experience fills in")
        XCTAssertEqual(r.startDay, "2026-12-14")
        XCTAssertEqual(r.openEndedWeeks, 12)
    }

    func testARequestWithoutDaysIsRejected() {
        guard case .failure(let e) = StudioCoachBridge.decodeRequest(["goals": [["kind": "health"]]], catalog: catalog,
                                                                     defaults: defaults,
                                                                     profile: AthleteProfile(computedFor: "2026-12-10"),
                                                                     limits: PlanLimits()) else {
            return XCTFail("accepted")
        }
        XCTAssertTrue(e.description.contains("days: missing"), e.description)
    }

    // MARK: Rendering

    func testRenderedOutputsAreValidJSONUnderTheirBounds() throws {
        guard case .success(let d) = StudioCoachBridge.decodeRequest(
            object(requestJSON), catalog: catalog, defaults: defaults,
            profile: AthleteProfile(computedFor: defaults.today), limits: PlanLimits()) else { return XCTFail("rejected") }
        let titles = StudioCoachBridge.titles(catalog)
        let candidates = PlanSolver.solve(d.value, catalog: catalog, now: 1)
        XCTAssertEqual(candidates.count, 3)
        let text = StudioCoachBridge.renderCandidates(candidates, notes: d.notes, titles: titles)
        let json = parsed(text)
        let list = try XCTUnwrap(json["candidates"] as? [[String: Any]])
        XCTAssertEqual(list.map { $0["strategy"] as? String }, ["primaryFirst", "balanced", "minimal"])
        XCTAssertNotNil(list[0]["week_1"] as? [Any])
        XCTAssertTrue((list[0]["goals"] as? [[String: Any]])?.allSatisfy { $0["coverage"] is String } ?? false)
        XCTAssertLessThan(text.count, 14_000, "three candidates grew to \(text.count) characters")

        let profile = AthleteProfile(
            oneRepMax: ["noop:back-squat": StudioEstimate(value: 102.5, low: 97, high: 108, basis: .personal, observations: 9)],
            strengthGainPerWeek: StudioEstimate(value: 0.006, basis: .population),
            volumeTolerance: [.legs: StudioEstimate(value: 14, low: 11, high: 17, basis: .personal, observations: 20)],
            experience: .intermediate,
            criticalSpeed: StudioEstimate(value: 3.4, low: 3.3, high: 3.5, basis: .personal, observations: 4),
            maxHeartRate: StudioEstimate(value: 188, basis: .measured), recentRunMinutesPerWeek: 140,
            longestRecentMinutes: [.running: 80],
            recoveryHours: [.intervals: StudioEstimate(value: 30, low: 24, high: 40, basis: .personal, observations: 6)],
            adherenceByWeekday: [.monday: StudioEstimate(value: 0.9, basis: .personal, observations: 10)],
            usualStartByWeekday: [.monday: 18 * 60 + 15], computedFor: defaults.today, sex: .male)
        let context = StudioCoachBridge.renderPlanContext(profile: profile, limits: PlanLimits(holdWeights: true),
                                                          equipment: ["barbell", "dumbbell"], active: decodedFullPlan(),
                                                          drafts: [], today: "2026-12-28", titles: titles)
        let c = parsed(context)
        XCTAssertLessThan(context.count, 6_000, "the plan context grew to \(context.count) characters")
        let p = try XCTUnwrap(c["profile"] as? [String: Any])
        let endurance = try XCTUnwrap(p["endurance"] as? [String: Any])
        let cs = try XCTUnwrap(endurance["critical_speed_pace_per_km"] as? [String: Any])
        XCTAssertEqual(cs["v"] as? String, "4:54")
        XCTAssertEqual(cs["range"] as? [String], ["4:46", "5:03"], "the faster end comes first")
        XCTAssertEqual((c["followed_plan"] as? [String: Any])?["current_week"] as? Int, 3)
        XCTAssertTrue(context.contains("Back Squat"), "a lift is named, not only keyed")

        let found = StudioCoachBridge.findExercises(catalog, query: "squat", pattern: nil, muscle: nil, equipment: nil,
                                                    available: ["dumbbell", "bench"])
        let f = parsed(found)
        let ids = (f["exercises"] as? [[String: Any]])?.compactMap { $0["id"] as? String } ?? []
        XCTAssertTrue(ids.contains("noop:back-squat"), found)
        XCTAssertTrue(ids.contains("noop:bulgarian-split-squat"), found)
        let back = (f["exercises"] as? [[String: Any]])?.first { $0["id"] as? String == "noop:back-squat" }
        XCTAssertEqual(back?["missing_gear"] as? Bool, true, "a barbell squat needs gear the wearer has not saved")

        let byMuscle = parsed(StudioCoachBridge.findExercises(catalog, query: nil, pattern: "hinge", muscle: "legs",
                                                              equipment: "barbell"))
        let hinge = (byMuscle["exercises"] as? [[String: Any]])?.compactMap { $0["id"] as? String } ?? []
        XCTAssertTrue(hinge.contains("noop:romanian-deadlift"), "\(byMuscle)")
        XCTAssertFalse(hinge.contains("noop:back-squat"))
        XCTAssertNotNil(parsed(StudioCoachBridge.findExercises(catalog, query: nil, pattern: "twirl", muscle: nil,
                                                               equipment: nil))["error"])
    }

    func testEscapedTextStaysValidJSON() {
        var o = object(fullPlan)
        o["title"] = "Quote \" backslash \\ newline \n tab \t bell \u{07} 🏃"
        guard case .success(let d) = StudioCoachBridge.decodePlan(o, catalog: catalog, defaults: defaults,
                                                                  origin: .coach, now: 1) else { return XCTFail("rejected") }
        let text = StudioCoachBridge.renderPlanOutline(d.value, today: defaults.today, titles: [:])
        XCTAssertEqual(parsed(text)["title"] as? String, o["title"] as? String)
    }

    // MARK: Revising

    func testChangesReviseOneWeekOrAPhaseAndRejectBadOnes() throws {
        let plan = try XCTUnwrap(decodedFullPlan())
        let easyRun = try XCTUnwrap(plan.week(1).first { $0.weekday == .thursday })
        let changes: [Any] = [
            ["op": "move_session", "week": 2, "session_id": easyRun.id, "weekday": "wednesday"],
            ["op": "remove_session", "phase": 1, "session_id": "p1-s4"],
            ["op": "add_session", "week": 3, "session": ["weekday": "sunday", "family": "walking", "minutes": 40]],
            ["op": "change_phase", "phase": "p2", "weeks": 3],
            ["op": "add_phase", "position": 2, "phase_spec": ["kind": "recovery", "weeks": 1, "sessions": [
                ["weekday": "wednesday", "family": "walking", "minutes": 30]]]],
            ["op": "order_goals", "goal_ids": ["squat"]],
            ["op": "set_title", "title": "Squat first"],
        ]
        guard case .success(let d) = StudioCoachBridge.applyChanges(changes, to: plan, catalog: catalog,
                                                                    defaults: defaults, now: 99) else {
            return XCTFail("rejected")
        }
        let out = d.value
        XCTAssertEqual(out.week(1).first { $0.id == easyRun.id }?.weekday, .wednesday)
        XCTAssertNil(out.week(0).first { $0.weekday == .friday }, "the mobility day left the phase template")
        XCTAssertEqual(out.week(2).last?.family, .walking)
        XCTAssertEqual(out.totalWeeks, 8)
        XCTAssertEqual(out.phases.map(\.kind), [.base, .recovery, .taper])
        XCTAssertEqual(out.phases[1].id, "p3")
        XCTAssertNil(out.overrides[7], "the race week fell outside the shorter taper")
        XCTAssertTrue(d.notes.contains { $0.contains("rewritten weeks 8") }, "\(d.notes)")
        XCTAssertEqual(out.goals.goals.map(\.id), ["squat", "race", "move"])
        XCTAssertEqual(out.title, "Squat first")
        XCTAssertEqual(out.updatedAt, 99)

        let bad: [Any] = [["op": "move_session", "week": 2, "session_id": "nope", "weekday": "friday"],
                          ["op": "teleport"],
                          ["op": "replace_session", "phase": 1, "session_id": "p1-s1",
                           "session": ["weekday": "monday", "exercises": [["exercise_id": "made-up", "sets": 3, "reps": 5]]]]]
        guard case .failure(let e) = StudioCoachBridge.applyChanges(bad, to: plan, catalog: catalog, defaults: defaults,
                                                                    now: 99) else {
            return XCTFail("bad changes were applied")
        }
        XCTAssertEqual(e.problems.count, 3, e.description)
        XCTAssertTrue(e.description.contains("nope is not a session of week 2"), e.description)
        XCTAssertTrue(e.description.contains("unknown op \"teleport\""), e.description)
        XCTAssertTrue(e.description.contains("made-up"), e.description)
    }

    func testTheContextCarriesWhatTheWearerSaidAndStaysSilentWithout() {
        XCTAssertEqual(StudioCoachBridge.renderFeedback([], spared: [], active: nil, today: "2026-12-14", titles: [:]), "")
        let rows = [StudioFeedback(id: "f1", planId: "p", day: "2026-12-10", kind: .feeling, sessionId: "s",
                                   family: .running, value: -1, createdAt: 1),
                    StudioFeedback.exercise("sq", planId: "p", day: "2026-12-11", likes: false, createdAt: 2),
                    StudioFeedback.week(planId: "p", week: 0, day: "2026-12-13", answer: .tooMuch, createdAt: 3)]
        let text = StudioCoachBridge.renderFeedback(rows, spared: [.knee], active: nil, today: "2026-12-14",
                                                    titles: ["sq": "Back Squat"])
        XCTAssertTrue(text.hasPrefix("What the wearer said"))
        XCTAssertTrue(text.contains("running -1.0 (1)"))
        XCTAssertTrue(text.contains("Dislikes: Back Squat"))
        XCTAssertTrue(text.contains("too much"))
        XCTAssertTrue(text.contains("Spared body parts now: knee"))
    }

    func testReasonsReachTheCoachOnlyInAHardWeekAndOwnWordsOnlyWithConsent() {
        var plan = StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "h", kind: .health)]),
                              availability: StudioAvailability(days: []), setup: StudioSetup(), startDay: "2026-01-05",
                              phases: [StudioPhase(kind: .base, weeks: 4, template: [])], createdAt: 0)
        plan.motives = [.sleep, .playWithKids]
        plan.ownWhy = "For my kids"
        XCTAssertEqual(StudioCoachBridge.renderMotives(plan, today: "2026-01-07", missed: 0, lastWeekAnswer: nil,
                                                       sharesOwnWhy: true), "")
        let hard = StudioCoachBridge.renderMotives(plan, today: "2026-01-07", missed: 2, lastWeekAnswer: nil,
                                                   sharesOwnWhy: false)
        XCTAssertTrue(hard.contains("hard_week"))
        XCTAssertTrue(hard.contains("sleep, playWithKids"))
        XCTAssertFalse(hard.contains("For my kids"))
        XCTAssertTrue(StudioCoachBridge.renderMotives(plan, today: "2026-01-07", missed: 0, lastWeekAnswer: 1,
                                                      sharesOwnWhy: true).contains("For my kids"))
    }
}
