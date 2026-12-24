import XCTest
@testable import StrandTraining

/// The engine's parts must agree: a plan the solver writes is one the validator has nothing to repair in, and the audit
/// raises no notice the solver's own rules forbid. A repair here means two parts read one rule differently.
final class StudioEngineAgreementTests: XCTestCase {

    private func context(_ request: StudioRequest) -> ValidationContext {
        ValidationContext(catalogue: PlanSolverTests.library, limits: request.limits, spared: request.setup.spare,
                          profile: request.profile, today: request.today)
    }

    private func scenarios() -> [(String, StudioRequest)] {
        let s = PlanSolverTests.self
        return [
            ("half marathon + strength", s.halfMarathonRequest()),
            ("muscle + health, 3 days", s.request([StudioGoal(id: "m", kind: .muscle), StudioGoal(id: "h", kind: .health)],
                                                  availability: s.days([.monday, .wednesday, .friday], minutes: 60))),
            ("strength, 4 days", s.request([StudioGoal(id: "s", kind: .strength)],
                                           availability: s.days([.monday, .tuesday, .thursday, .friday], minutes: 75))),
            ("endurance + mobility, 5 days", s.request([StudioGoal(id: "e", kind: .endurance, family: .running),
                                                        StudioGoal(id: "mo", kind: .mobility)],
                                                       availability: s.days([.monday, .tuesday, .wednesday, .friday, .saturday],
                                                                            minutes: 50))),
            ("busy week", s.request([StudioGoal(id: "h", kind: .health)],
                                    availability: s.days([.tuesday, .thursday], minutes: 30))),
            ("beginner, spared knee", s.request([StudioGoal(id: "s", kind: .strength), StudioGoal(id: "h", kind: .health)],
                                                 availability: s.days([.monday, .wednesday, .friday], minutes: 45),
                                                 experience: .beginner, spare: [.knee])),
        ]
    }

    func testValidatorRepairsNothingTheSolverWrote() {
        var report: [String] = []
        for (name, request) in scenarios() {
            for candidate in PlanSolver.solve(request, catalog: PlanSolverTests.library) {
                let (_, findings) = PlanValidator.validate(candidate.plan, context: context(request))
                for f in findings where f.severity == .repaired || f.severity == .blocking {
                    report.append("\(name) / \(candidate.strategy): \(f.code) week \(f.weekIndex ?? -1) \(f.values)")
                }
            }
        }
        XCTAssertTrue(report.isEmpty, report.joined(separator: "\n"))
    }

    func testAuditRaisesNoNoticeTheSolverForbids() {
        let forbidden: Set<StudioFinding.Code> = [.loadRampSteep, .noRestDay, .goalUncovered]
        var report: [String] = []
        for (name, request) in scenarios() {
            for candidate in PlanSolver.solve(request, catalog: PlanSolverTests.library) {
                let audit = PlanAudit.audit(candidate.plan, context: context(request))
                for f in audit.findings where forbidden.contains(f.code) {
                    report.append("\(name) / \(candidate.strategy): \(f.code) week \(f.weekIndex ?? -1) \(f.values)")
                }
            }
        }
        XCTAssertTrue(report.isEmpty, report.joined(separator: "\n"))
    }
}
