import XCTest
@testable import StrandTraining

/// Round-2 plan E slice 2: critical swim speed from a stated test, and pool sessions in whole lengths.
final class StudioSwimTests: XCTestCase {
    private let start = PlanSolverTests.start

    private func profile(css: Double?, experience: TrainingExperience = .intermediate) -> AthleteProfile {
        AthleteProfile(experience: experience, computedFor: start,
                       criticalSwimSpeed: css.map { StudioEstimate(value: $0, basis: .personal) })
    }

    func testCriticalSwimSpeedFromTheTwoTimes() throws {
        // 400 m in 6:00 and 200 m in 2:50: 200 / 190 s.
        XCTAssertEqual(try XCTUnwrap(StudioSwim.css(t400: 360, t200: 170)), 200.0 / 190, accuracy: 1e-9)
        XCTAssertNil(StudioSwim.css(t400: 340, t200: 170), "a 400 m swum as fast per length as the 200 m is no test")
        XCTAssertNil(StudioSwim.css(t400: 1200, t200: 500), "slower than 0.5 m/s")
        XCTAssertNil(StudioSwim.css(t400: 360, t200: 0))
        var setup = StudioSetup()
        setup.statedSwim400S = 360; setup.statedSwim200S = 170
        XCTAssertEqual(setup.effectiveProfile(profile(css: nil)).criticalSwimSpeed?.basis, .personal)
        XCTAssertEqual(setup.effectiveProfile(profile(css: 1.4)).criticalSwimSpeed?.value, 1.4, "a known value wins")
    }

    func testEverySwimBandReadsBackAsItsOwnEffort() {
        for (effort, band) in StudioTargetResolver.cssShare {
            for share in [band.lowerBound, (band.lowerBound + band.upperBound) / 2] {
                XCTAssertEqual(StudioTargetResolver.effort(ofCSSShare: share), effort, "\(effort) at \(share)")
            }
        }
        let r = StudioTargetResolver.resolve(.cssShare(low: 0.97, high: 1.01), profile: profile(css: 1.0), family: .swimming)
        XCTAssertEqual(r.effort, .threshold)
        // 1 m/s: 1000 s per km at CSS, so 990 to 1031 s per km.
        XCTAssertEqual(r.paceBand, 990...1031)
        let effort = StudioTargetResolver.resolve(.effort(.easy), profile: profile(css: 1.0), family: .swimming)
        XCTAssertNotNil(effort.paceBand, "an effort on a swim resolves to a pace once a swim speed is known")
        let run = StudioTargetResolver.resolve(.effort(.easy), profile: profile(css: 1.0), family: .running)
        XCTAssertNil(run.paceBand, "a swim speed is never read as a running pace")
    }

    func testPoolSessionsKeepWholeLengthsAndTheirTime() {
        for pool in [25, 50] {
            for kind in [SolverItem.Kind.long, .easy, .quality] {
                for phase in [StudioPhase.Kind.base, .build, .peak] {
                    for minutes in [20, 30, 45, 60] {
                        let p = profile(css: 1.1)
                        let s = StudioSwim.session(id: "s", kind: kind, minutes: minutes, weekday: .monday, phase: phase,
                                                   profile: p, pool: pool, serves: [], primaryId: nil)
                        XCTAssertLessThanOrEqual(StudioDuration.minutes(s, profile: p), Double(minutes) + 0.01,
                                                 "\(kind) \(phase) \(minutes) in \(pool) m")
                        guard case .endurance(let e) = s.content else { return XCTFail("not endurance") }
                        for step in e.flattened {
                            if case .meters(let m) = step.length {
                                XCTAssertEqual(m.truncatingRemainder(dividingBy: Double(pool)), 0, "\(m) m in a \(pool) m pool")
                            }
                        }
                        XCTAssertTrue(e.flattened.contains { $0.role == .drill })
                        XCTAssertTrue(e.flattened.filter { $0.role == .drill }.allSatisfy { StudioSwim.drills.contains($0.cue ?? "") })
                    }
                }
            }
        }
    }

    func testWithoutATestSwimsCarryEffortsAndABeginnerSwimsDrills() {
        let s = StudioSwim.session(id: "s", kind: .quality, minutes: 45, weekday: .monday, phase: .build,
                                   profile: profile(css: nil), pool: 25, serves: [], primaryId: nil)
        guard case .endurance(let e) = s.content else { return XCTFail("not endurance") }
        XCTAssertFalse(e.flattened.contains { if case .cssShare? = $0.target { return true }; return false })
        let p = profile(css: 1.0, experience: .beginner)
        let b = StudioSwim.session(id: "b", kind: .easy, minutes: 45, weekday: .monday, phase: .base,
                                   profile: p, pool: 25, serves: [], primaryId: nil)
        guard case .endurance(let be) = b.content else { return XCTFail("not endurance") }
        let drill = be.flattened.filter { $0.role == .drill }.reduce(0.0) { $0 + StudioDuration.seconds($1, session: b, profile: p) }
        XCTAssertGreaterThanOrEqual(drill / (StudioDuration.minutes(b, profile: p) * 60), 1.0 / 3 - 0.05)
    }

    func testTheSwimmersPlanAimsAtItsSwimSpeed() throws {
        let swimmer = StudioPersonaBankTests.personas.first { $0.id == "swimmer" }!.request
        let plan = try XCTUnwrap(PlanSolver.solve(swimmer, catalog: PlanSolverTests.library).first).plan
        let steps = plan.phases.flatMap(\.template).flatMap { s -> [StudioStep] in
            if case .endurance(let e) = s.content { return e.flattened }
            return []
        }
        XCTAssertTrue(steps.contains { if case .cssShare? = $0.target { return true }; return false })
        XCTAssertTrue(plan.phases.flatMap(\.template).contains { $0.title == "Technique swim" })
        // A 50 m pool keeps whole 50 m lengths as the weeks grow.
        var fifty = swimmer
        fifty.setup.poolLengthM = 50
        let long = try XCTUnwrap(PlanSolver.solve(fifty, catalog: PlanSolverTests.library).first).plan
        for w in 0..<long.totalWeeks {
            for s in long.week(w) {
                guard case .endurance(let e) = s.content else { continue }
                for step in e.flattened {
                    if case .meters(let m) = step.length { XCTAssertEqual(m.truncatingRemainder(dividingBy: 50), 0, "week \(w + 1): \(m)") }
                }
            }
        }
        let setup = try JSONDecoder().decode(StudioSetup.self, from: try JSONEncoder().encode(StudioSetup()))
        XCTAssertNil(setup.statedSwim400S); XCTAssertNil(setup.poolLengthM)
    }
    func testSwimBarsAreDrawnAtSwimSpeedNotRunningPace() throws {
        let p = profile(css: 1.2)
        let s = StudioSwim.session(id: "s", kind: .easy, minutes: 30, weekday: .monday, phase: .base,
                                   profile: p, pool: 25, serves: [], primaryId: nil)
        guard case .endurance(let e) = s.content else { return XCTFail("not endurance") }
        let drawn = try XCTUnwrap(StudioDuration.drawnSwimSeconds(s, profile: p))
        XCTAssertEqual(drawn.count, e.flattened.count)
        XCTAssertEqual(drawn.reduce(0, +) / 60, StudioDuration.minutes(s, profile: p), accuracy: 0.5,
                       "with a swim test the bars and the planned minutes read one rule")
        // Without a test the lengths fall back to a recreational swimmer, still about two minutes per 100 m easy.
        let untested = try XCTUnwrap(StudioDuration.drawnSwimSeconds(s, profile: nil))
        for (step, seconds) in zip(e.flattened, untested) {
            if case .meters(let m) = step.length, step.target?.effort == .easy {
                XCTAssertEqual(seconds / m * 100, 119, accuracy: 3, "easy lengths near 2:00 per 100 m")
            }
        }
        var run = s
        run.family = .running
        XCTAssertNil(StudioDuration.drawnSwimSeconds(run, profile: p), "only a swim is drawn at swim speed")
    }
}
