import XCTest
@testable import StrandTraining

final class SessionRegulationTests: XCTestCase {

    /// Critical speed 4.0 m/s (4:10 per km), maximal heart rate 190 (personal), resting 50 (measured).
    private let runner = AthleteProfile(criticalSpeed: StudioEstimate(value: 4.0, basis: .personal),
                                        maxHeartRate: StudioEstimate(value: 190, basis: .personal),
                                        restingHeartRate: StudioEstimate(value: 50, basis: .measured),
                                        computedFor: "2026-12-10")

    // MARK: Target resolution

    func testEffortResolvesToPaceFromCriticalSpeedAndHeartRateFromReserve() {
        let r = StudioTargetResolver.resolve(.effort(.easy), profile: runner)
        XCTAssertEqual(r.effort, .easy)
        XCTAssertEqual(r.paceBand, 313...357)        // 1000 / (4 x 0.80) ... 1000 / (4 x 0.70)
        XCTAssertEqual(r.heartRateBand, 120...141)   // 50 + 0.50 x 140 ... 50 + 0.65 x 140
        XCTAssertEqual(r.basis, .personal)
    }

    func testWithoutProfileThePopulationMaximumIsUsedAndFlagged() {
        let r = StudioTargetResolver.resolve(.effort(.easy), profile: nil, populationMaxHeartRate: 180)
        XCTAssertNil(r.paceBand, "no population critical speed is invented")
        XCTAssertEqual(r.heartRateBand, 108...126)   // zone 2 = 60 to 70 % of 180
        XCTAssertEqual(r.basis, .population)

        let none = StudioTargetResolver.resolve(.effort(.easy), profile: nil)
        XCTAssertNil(none.heartRateBand)
        XCTAssertNil(none.paceBand)
        XCTAssertNil(none.basis)
    }

    func testPopulationRestingWithMeasuredMaximumIsFlaggedPopulation() {
        var p = runner
        p.restingHeartRate = StudioEstimate(value: 60, basis: .population)
        XCTAssertEqual(StudioTargetResolver.resolve(.effort(.steady), profile: p).basis, .population)
    }

    func testCriticalSpeedPaceIsOnlyForRunning() {
        let walk = StudioTargetResolver.resolve(.effort(.easy), profile: runner, family: .walking)
        XCTAssertNil(walk.paceBand)
        XCTAssertNotNil(walk.heartRateBand)
        let typed = StudioTargetResolver.resolve(.pace(fastS: 540, slowS: 600), profile: runner, family: .walking)
        XCTAssertEqual(typed.paceBand, 540...600, "a pace the wearer typed is kept")
        XCTAssertFalse(typed.effortKnown)
    }

    func testZoneUsesTheAppsMaximalHeartRateScale() {
        let r = StudioTargetResolver.resolve(.zone(4), profile: runner)
        XCTAssertEqual(r.heartRateBand, 152...171)
        XCTAssertEqual(r.effort, .threshold)
        let custom = StudioTargetResolver.resolve(.zone(2), profile: runner,
                                                  zoneEdges: [0.55, 0.65, 0.75, 0.85, 0.92, 1.0])
        XCTAssertEqual(custom.heartRateBand, 124...143)
    }

    func testAbsoluteTargetsReadAgainstTheAthlete() {
        XCTAssertEqual(StudioTargetResolver.effort(of: .pace(fastS: 320, slowS: 350), profile: runner), .easy)
        XCTAssertEqual(StudioTargetResolver.effort(of: .pace(fastS: 250, slowS: 260), profile: runner), .threshold)
        XCTAssertEqual(StudioTargetResolver.effort(of: .heartRate(low: 140, high: 150), profile: runner), .steady)
        var noRest = runner
        noRest.restingHeartRate = nil
        XCTAssertEqual(StudioTargetResolver.effort(of: .heartRate(low: 140, high: 150), profile: noRest), .steady)
        XCTAssertNil(StudioTargetResolver.effort(of: .pace(fastS: 300, slowS: 320), profile: nil))
        XCTAssertNil(StudioTargetResolver.effort(of: .heartRate(low: 150, high: 160), profile: nil))
        XCTAssertNil(StudioTargetResolver.effort(of: .power(low: 200, high: 220), profile: runner))
    }

    func testEveryEffortBandReadsBackAsItsEffort() {
        for e in StudioEffort.allCases {
            let share = StudioTargetResolver.criticalSpeedShare[e]!
            XCTAssertEqual(StudioTargetResolver.effort(ofCriticalSpeedShare: share.lowerBound), e)
            XCTAssertEqual(StudioTargetResolver.effort(ofCriticalSpeedShare: (share.lowerBound + share.upperBound) / 2), e)
            let band = StudioTargetResolver.resolve(.effort(e), profile: runner).paceBand!
            XCTAssertEqual(StudioTargetResolver.effort(of: .pace(fastS: band.lowerBound, slowS: band.upperBound),
                                                       profile: runner), e, "\(e)")
            guard e != .sprint else { continue }   // heart rate never reads as a sprint
            let hr = StudioTargetResolver.resolve(.effort(e), profile: runner).heartRateBand!
            XCTAssertEqual(StudioTargetResolver.effort(of: .heartRate(low: hr.lowerBound, high: hr.upperBound),
                                                       profile: runner), e, "\(e)")
        }
    }

    // MARK: Strength

    func testE1RMIsTheAppsEpley() {
        XCTAssertEqual(SessionRegulation.e1RM(weightKg: 100, reps: 5)!, 116.667, accuracy: 0.001)
        XCTAssertEqual(SessionRegulation.e1RM(weightKg: 100, reps: 5, rir: 2)!, 123.333, accuracy: 0.001)
        XCTAssertEqual(SessionRegulation.e1RM(weightKg: 100, reps: 1), 100)
        XCTAssertNil(SessionRegulation.e1RM(weightKg: 100, reps: 10, rir: 3), "13 effective reps is out of range")
        XCTAssertNil(SessionRegulation.e1RM(weightKg: 100, reps: 5, rir: 5), "reserve above 4 is not read")
        XCTAssertNil(SessionRegulation.e1RM(weightKg: 0, reps: 5))
    }

    func testPercentTableIsMonotonicAndRoundTrips() {
        let table = SessionRegulation.percentTable
        XCTAssertEqual(table[1], 1)
        for r in 2...12 { XCTAssertLessThan(table[r]!, table[r - 1]!) }
        XCTAssertNil(SessionRegulation.percentOf1RM(repsToFailure: 13))
        for (reps, rir) in [(3, 2.0), (5, 1.0), (8, 2.0), (10, 0.0)] {
            let e = SessionRegulation.e1RM(weightKg: 80, reps: reps, rir: rir)!
            XCTAssertEqual(e * SessionRegulation.percentOf1RM(repsToFailure: Double(reps) + rir)!, 80, accuracy: 1e-9)
        }
    }

    func testFiveRepsWeighLessThanThreeAtTheSameReserve() {
        let five = SessionRegulation.nextSetLoad(e1RM: 120, targetRepsMin: 5, targetRepsMax: 5, targetRIR: 2,
                                                 lastSet: nil, weightStepKg: 2.5)
        let three = SessionRegulation.nextSetLoad(e1RM: 120, targetRepsMin: 3, targetRepsMax: 3, targetRIR: 2,
                                                  lastSet: nil, weightStepKg: 2.5)
        XCTAssertEqual(five, 95)      // 120 / (1 + 7/30) = 97.3
        XCTAssertEqual(three, 102.5)  // 120 / (1 + 5/30) = 102.9
        XCTAssertLessThan(five!, three!)
    }

    func testLoadsRoundDownToThePlateStep() {
        func load(_ step: Double) -> Double? {
            SessionRegulation.nextSetLoad(e1RM: 100, targetRepsMin: 8, targetRepsMax: 8, targetRIR: 2.5,
                                          lastSet: nil, weightStepKg: step)
        }
        // 100 / (1 + 10.5/30) = 74.07
        XCTAssertEqual(load(2.5), 72.5)
        XCTAssertEqual(load(2), 74)
        XCTAssertEqual(load(0), 74, "a missing step falls back to 0.5 kg")
        XCTAssertNil(SessionRegulation.nextSetLoad(e1RM: nil, targetRepsMin: 5, targetRepsMax: 5, targetRIR: 2,
                                                   lastSet: nil, weightStepKg: 2.5))
    }

    func testASetWithinOneRepOfItsReserveKeepsItsLoad() {
        let next = SessionRegulation.nextSetLoad(e1RM: 130, targetRepsMin: 5, targetRepsMax: 5, targetRIR: 2,
                                                 lastSet: (100, 5, 1), weightStepKg: 2.5)
        XCTAssertEqual(next, 100)
        let unrated = SessionRegulation.nextSetLoad(e1RM: 130, targetRepsMin: 4, targetRepsMax: 6, targetRIR: 2,
                                                    lastSet: (100, 4, nil), weightStepKg: 2.5)
        XCTAssertEqual(unrated, 100)
    }

    func testAnEasySetRisesAtMostFivePercentAndAHardSetFalls() {
        // 5 reps with 4 in reserve: today 130, aim 7 to failure gives 105.4, capped at +5 %.
        XCTAssertEqual(SessionRegulation.nextSetLoad(e1RM: nil, targetRepsMin: 5, targetRepsMax: 5, targetRIR: 2,
                                                     lastSet: (100, 5, 4), weightStepKg: 2.5), 105)
        // 3 reps to failure: today 110, aim 7 to failure gives 89.2.
        XCTAssertEqual(SessionRegulation.nextSetLoad(e1RM: nil, targetRepsMin: 5, targetRepsMax: 5, targetRIR: 2,
                                                     lastSet: (100, 3, 0), weightStepKg: 2.5), 87.5)
    }

    func testOutsideTheFormulaTheFixedStepsApply() {
        // 15 + 2 to failure is beyond 12: +2.5 % when clearly easier, -5 % when clearly harder.
        XCTAssertEqual(SessionRegulation.nextSetLoad(e1RM: nil, targetRepsMin: 12, targetRepsMax: 15, targetRIR: 2,
                                                     lastSet: (40, 15, 4), weightStepKg: 1), 41)
        XCTAssertEqual(SessionRegulation.nextSetLoad(e1RM: nil, targetRepsMin: 12, targetRepsMax: 15, targetRIR: 2,
                                                     lastSet: (40, 9, 0), weightStepKg: 1), 38)
    }

    func testBackoffFromTheTopSet() {
        XCTAssertEqual(SessionRegulation.topSetBackoff(topSetKg: 100, backoffShare: 0.9, weightStepKg: 2.5), 90)
        XCTAssertEqual(SessionRegulation.topSetBackoff(topSetKg: 101, backoffShare: 0.85, weightStepKg: 2.5), 85)
        XCTAssertEqual(SessionRegulation.topSetBackoff(topSetKg: 100, backoffShare: 0.2, weightStepKg: 2.5), 50)
        XCTAssertEqual(SessionRegulation.topSetBackoff(topSetKg: 1, backoffShare: 0.8, weightStepKg: 2.5), 2.5)
    }

    // MARK: Pace hints

    private func replay(_ paces: [Double], band: ClosedRange<Int>) -> [GuidedStep.Cue?] {
        var previous: GuidedStep.Cue?
        return paces.map { pace in
            let cue = SessionRegulation.paceFeedback(current: pace, band: band, previous: previous)
            previous = cue ?? previous
            return cue
        }
    }

    func testNoiseInsideTheHysteresisNeverSpeaks() {
        var seed: UInt64 = 42
        let paces: [Double] = (0..<600).map { _ in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return 310 + Double(Int(seed >> 33) % 25) - 12      // 298 ... 322 around a 300...320 band
        }
        XCTAssertTrue(replay(paces, band: 300...320).allSatisfy { $0 == .holdIt })
    }

    func testAPaceHoveringAtTheEdgeDoesNotFlap() {
        let paces: [Double] = [295, 290, 293, 289, 296, 292, 290, 298, 301, 302, 304, 306]
        let cues = replay(paces, band: 300...320)
        let changes = zip(cues, cues.dropFirst()).filter { $0 != $1 }.count
        XCTAssertEqual(cues[1], .slowDown)
        XCTAssertEqual(changes, 2, "\(cues)")
        XCTAssertEqual(cues.last, .holdIt)
    }

    func testTooSlowAsksToSpeedUpUntilClearlyBack() {
        XCTAssertEqual(replay([335, 325, 317, 316], band: 300...320), [.speedUp, .speedUp, .speedUp, .holdIt])
        XCTAssertNil(SessionRegulation.paceFeedback(current: 0, band: 300...320))
    }

    // MARK: Recovery and drift

    func testHeartRateRecoveryEndsBelowTheValueOrAtTheCap() {
        let step = StudioStepLength.untilHeartRateBelow(bpm: 120, maxSeconds: 180)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: 130, step: step, elapsedS: 60), .running)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: 119, step: step, elapsedS: 5), .running)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: 119, step: step, elapsedS: 30), .reached)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: nil, step: step, elapsedS: 179), .running)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: nil, step: step, elapsedS: 180), .capped)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: 125, step: step, elapsedS: 200), .capped)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: nil, step: .seconds(60), elapsedS: 60), .reached)
        XCTAssertEqual(SessionRegulation.recoveryDone(heartRate: 90, step: .open, elapsedS: 900), .running)
    }

    private func steady(minutes: Int, hrFrom: Double, hrTo: Double, pace: (Int) -> Double = { _ in 360 })
        -> [SessionRegulation.DriftSample] {
        stride(from: 0, through: minutes * 60, by: 30).map { t in
            let share = max(0, Double(t - 300)) / Double(max(1, minutes * 60 - 300))
            return .init(elapsedS: t, heartRate: hrFrom + (hrTo - hrFrom) * share, paceSPerKm: pace(t))
        }
    }

    func testDriftOffersAShorterStepOnlyAfterTwentyMinutes() {
        let drifting = steady(minutes: 25, hrFrom: 140, hrTo: 170)
        let notice = SessionRegulation.driftNotice(samples: drifting, effort: .easy)
        XCTAssertEqual(notice?.offerShorter, true)
        XCTAssertGreaterThan(notice!.decouplingPercent, 8)
        XCTAssertNil(SessionRegulation.driftNotice(samples: drifting.filter { $0.elapsedS <= 19 * 60 }, effort: .easy))
    }

    func testDriftStaysQuietOnASteadyHeartRateHardEffortsOrChangingPace() {
        let flat = SessionRegulation.driftNotice(samples: steady(minutes: 30, hrFrom: 145, hrTo: 147), effort: .steady)
        XCTAssertEqual(flat?.offerShorter, false)
        XCTAssertNil(SessionRegulation.driftNotice(samples: steady(minutes: 30, hrFrom: 140, hrTo: 175),
                                                   effort: .threshold))
        XCTAssertNil(SessionRegulation.driftNotice(samples: steady(minutes: 30, hrFrom: 140, hrTo: 175), effort: nil))
        let speeding = steady(minutes: 30, hrFrom: 140, hrTo: 175) { $0 < 1000 ? 360 : 320 }
        XCTAssertNil(SessionRegulation.driftNotice(samples: speeding, effort: .easy))
    }
}
