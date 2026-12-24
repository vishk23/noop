import XCTest
@testable import StrandTraining

/// Age and balance in the Studio (round-2 plan E slice 6).
final class StudioBalanceTests: XCTestCase {
    func testFromSixtyTheMaintenanceDoseIsTwoSessionsOfTwoSets() {
        let dose = Periodization.maintenanceDose(age: 67)
        XCTAssertEqual(dose.strengthSessions, 2)
        XCTAssertEqual(dose.setsPerExercise, 2)
        XCTAssertEqual(Periodization.maintenanceDose(age: nil).setsPerExercise, 1)
    }

    func testTheBalanceOfferIsOnlyFromSixtyFive() {
        XCTAssertFalse(StudioSetup.offersBalance(age: nil))
        XCTAssertFalse(StudioSetup.offersBalance(age: 64))
        XCTAssertTrue(StudioSetup.offersBalance(age: 65))
        XCTAssertFalse(StudioSetup().wantsBalance)
        XCTAssertFalse(StudioSetup(addsBalance: false).wantsBalance)
    }

    func testThreeBalanceDaysFitWithoutRepairsOrNotices() throws {
        let persona = try XCTUnwrap(StudioPersonaBankTests.personas.first { $0.id == "golfer68" })
        let request = persona.request
        let context = ValidationContext(catalogue: PlanSolverTests.library, limits: request.limits,
                                        spared: request.setup.spare, profile: request.profile, age: request.age,
                                        today: request.today)
        for c in PlanSolver.solve(request, catalog: PlanSolverTests.library) {
            for w in 0..<c.plan.totalWeeks {
                let balance = c.plan.week(w).filter { $0.reasons.contains(.balance) }
                XCTAssertEqual(Set(balance.map(\.weekday)).count, 3, "\(c.strategy) week \(w + 1)")
                for b in balance {
                    XCTAssertEqual(b.title, "Balance")
                    XCTAssertTrue(StudioConstants.balanceMinutes.contains(b.minutes), "\(b.minutes) min")
                    guard case .mobility(let drills) = b.content else { return XCTFail("balance block holds drills") }
                    XCTAssertEqual(drills.first?.key, "knee-bend")
                }
            }
            let repaired = PlanValidator.validate(c.plan, context: context).findings.filter { $0.severity == .repaired }
            XCTAssertEqual(repaired.map(\.code), [], "\(c.strategy)")
            XCTAssertFalse(PlanAudit.audit(c.plan, context: context).findings.contains { $0.code == .balanceDaysShort })
        }
    }

    func testTheAuditNamesShortBalanceWeeksFromSixtyFiveOnly() throws {
        let persona = try XCTUnwrap(StudioPersonaBankTests.personas.first { $0.id == "over60" })
        let plan = try XCTUnwrap(PlanSolver.solve(persona.request, catalog: PlanSolverTests.library).first).plan
        func codes(_ age: Int?) -> [StudioFinding.Code] {
            let context = ValidationContext(catalogue: PlanSolverTests.library, age: age, today: persona.request.today)
            return PlanAudit.audit(plan, context: context).findings.map(\.code)
        }
        XCTAssertTrue(codes(67).contains(.balanceDaysShort), "a health goal at 67 without balance days")
        XCTAssertFalse(codes(60).contains(.balanceDaysShort))
        XCTAssertFalse(codes(nil).contains(.balanceDaysShort))
    }

    func testAMobilityGoalKeepsItsStretchesBesideBalance() throws {
        var request = try XCTUnwrap(StudioPersonaBankTests.personas.first { $0.id == "over60" }).request
        request.setup.addsBalance = true
        let plan = try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library).first).plan
        let balance = plan.week(0).filter { $0.reasons.contains(.balance) }
        XCTAssertFalse(balance.isEmpty)
        for b in balance {
            guard case .mobility(let drills) = b.content else { return XCTFail("balance block holds drills") }
            XCTAssertTrue(drills.contains { $0.key == "hip-90-90" }, "the mobility goal keeps its stretches")
            XCTAssertTrue(drills.contains { $0.key == "knee-bend" })
        }
    }

    func testOlderSetupsDecodeWithoutTheBalanceAnswer() throws {
        let data = try JSONEncoder().encode(StudioSetup())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "addsBalance")
        let setup = try JSONDecoder().decode(StudioSetup.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(setup.addsBalance)
    }
}

extension StudioBalanceTests {
    /// Three 30-minute days with balance on: two short strength blocks still fit beside three balance blocks (S47).
    func testBalanceDoesNotSqueezeStrengthOnThirtyMinuteDays() throws {
        var request = try XCTUnwrap(StudioPersonaBankTests.personas.first { $0.id == "littleTime" }).request
        request.availability = StudioAvailability(days: [.init(weekday: .monday, minutes: 30),
                                                         .init(weekday: .wednesday, minutes: 30),
                                                         .init(weekday: .friday, minutes: 30)])
        request.age = 68
        request.setup.addsBalance = true
        for c in PlanSolver.solve(request, catalog: PlanSolverTests.library) {
            let week = c.plan.week(0)
            let strength = week.filter { $0.family == .strength }
            XCTAssertGreaterThanOrEqual(strength.count, 2, "\(c.strategy)")
            XCTAssertEqual(Set(week.filter { $0.reasons.contains(.balance) }.map(\.weekday)).count, 3)
            for day in Set(week.map(\.weekday)) {
                XCTAssertLessThanOrEqual(week.filter { $0.weekday == day }.reduce(0) { $0 + $1.minutes }, 30)
            }
        }
    }
}
