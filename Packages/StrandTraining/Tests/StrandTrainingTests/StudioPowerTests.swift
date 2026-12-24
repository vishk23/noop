import XCTest
@testable import StrandTraining

/// Round-2 plan E slice 1c: rides aimed as shares of a critical power the wearer states.
final class StudioPowerTests: XCTestCase {
    private let start = PlanSolverTests.start

    private func profile(cp: Double?) -> AthleteProfile {
        AthleteProfile(computedFor: start, criticalPower: cp.map { StudioEstimate(value: $0, basis: .personal) })
    }

    func testEveryPowerBandReadsBackAsItsOwnEffort() {
        for (effort, band) in StudioTargetResolver.criticalPowerShare {
            for share in [band.lowerBound, (band.lowerBound + band.upperBound) / 2, band.upperBound] {
                XCTAssertEqual(StudioTargetResolver.effort(ofCriticalPowerShare: share), effort, "\(effort) at \(share)")
            }
        }
        XCTAssertEqual(StudioTargetResolver.effort(ofCriticalPowerShare: 0.5599), .recovery)
        XCTAssertEqual(StudioTargetResolver.effort(ofCriticalPowerShare: 1.0299), .threshold)
        XCTAssertEqual(StudioTargetResolver.effort(ofCriticalPowerShare: 1.03), .hard)
    }

    func testAnEffortOnARideResolvesToWatts() {
        let r = StudioTargetResolver.resolve(.effort(.threshold), profile: profile(cp: 250), family: .cycling)
        XCTAssertEqual(r.powerBand, 238...255)
        XCTAssertEqual(r.basis, .personal)
        let run = StudioTargetResolver.resolve(.effort(.threshold), profile: profile(cp: 250), family: .running)
        XCTAssertNil(run.powerBand, "critical power is a cycling value")
        let share = StudioTargetResolver.resolve(.criticalPowerShare(low: 0.56, high: 0.75), profile: profile(cp: 200),
                                                 family: .cycling)
        XCTAssertEqual(share.effort, .easy)
        XCTAssertEqual(share.powerBand, 112...150)
    }

    func testWattsReadAsAnEffortOnlyWithACriticalPower() {
        XCTAssertEqual(StudioTargetResolver.effort(of: .power(low: 240, high: 260), profile: profile(cp: 250),
                                                   family: .cycling), .threshold)
        XCTAssertNil(StudioTargetResolver.effort(of: .power(low: 240, high: 260), profile: profile(cp: nil),
                                                 family: .cycling))
    }

    func testAStatedPowerEntersOnlyWithoutAMeasuredOneAndInRange() {
        var setup = StudioSetup()
        setup.statedCriticalPowerW = 240
        XCTAssertEqual(setup.effectiveProfile(profile(cp: nil)).criticalPower,
                       StudioEstimate(value: 240, basis: .personal))
        let measured = AthleteProfile(computedFor: start, criticalPower: StudioEstimate(value: 300, basis: .measured))
        XCTAssertEqual(setup.effectiveProfile(measured).criticalPower?.value, 300, "a measured value always wins")
        setup.statedCriticalPowerW = 900
        XCTAssertNil(setup.effectiveProfile(profile(cp: nil)).criticalPower)
    }

    func testRidesCarryPowerSharesOnlyWithAPower() throws {
        let rider = StudioPersonaBankTests.personas.first { $0.id == "riderPower" }!.request
        let plan = try XCTUnwrap(PlanSolver.solve(rider, catalog: PlanSolverTests.library).first).plan
        let targets = plan.phases.flatMap(\.template).filter { $0.family == .cycling }.flatMap { s -> [StudioTarget] in
            if case .endurance(let e) = s.content { return e.flattened.compactMap(\.target) }
            return []
        }
        XCTAssertFalse(targets.isEmpty)
        XCTAssertTrue(targets.contains { if case .criticalPowerShare = $0 { return true }; return false })
        var without = rider
        without.setup.statedCriticalPowerW = nil
        let plain = try XCTUnwrap(PlanSolver.solve(without, catalog: PlanSolverTests.library).first).plan
        let plainTargets = plain.phases.flatMap(\.template).flatMap { s -> [StudioTarget] in
            if case .endurance(let e) = s.content { return e.flattened.compactMap(\.target) }
            return []
        }
        XCTAssertFalse(plainTargets.contains { if case .criticalPowerShare = $0 { return true }; return false })
    }

    func testPlansAndSetupsFromBeforeDecode() throws {
        let setup = try JSONDecoder().decode(StudioSetup.self, from: try JSONEncoder().encode(StudioSetup()))
        XCTAssertNil(setup.statedCriticalPowerW)
        // A step written before this round, as stored.
        let json = #"{"id":"s","role":"work","length":{"seconds":{"_0":600}},"target":{"criticalSpeedShare":{"low":0.9,"high":1}},"children":[],"repeats":1}"#
        let step = try JSONDecoder().decode(StudioStep.self, from: Data(json.utf8))
        XCTAssertEqual(step.target, .criticalSpeedShare(low: 0.9, high: 1))
        let round = try JSONDecoder().decode(StudioTarget.self,
                                             from: try JSONEncoder().encode(StudioTarget.criticalPowerShare(low: 0.95, high: 1.02)))
        XCTAssertEqual(round, .criticalPowerShare(low: 0.95, high: 1.02))
        let encoded = String(data: try JSONEncoder().encode(AthleteProfile(computedFor: start)), encoding: .utf8)!
        XCTAssertFalse(encoded.contains("criticalPower"), "a profile without power encodes as before")
    }
}
