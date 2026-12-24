import XCTest
import WhoopStore
import StrandAnalytics
@testable import Strand

/// Pins the coach's cycle line (phase 3, Q55): the one resolved phase the cycle page draws
/// (`CycleCurrentPhase`, logged period first), and only with the separate coach consent, tracking on and the
/// audience rule. The old line z-scored the deviation against absolute skin-temperature bounds and never
/// produced a phase.
@MainActor
final class CoachCyclePhaseReadinessTests: XCTestCase {

    override func tearDown() {
        for key in [AppModel.cycleAwarenessKey, CycleAwarenessPrefs.coachConsentKey, "profile.sex", CycleContext.key] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        super.tearDown()
    }

    private func makeEngine() -> AICoachEngine {
        let repo = Repository(deviceId: "test-cycle-phase-\(UUID().uuidString)")
        let engine = AICoachEngine(repo: repo)
        engine.cyclePhaseLine = AICoachEngine.cyclePhaseLine(
            CycleCurrentPhase.Reading(phase: .period, source: .loggedPeriod, cycleDay: 2, engineDayRange: nil))
        return engine
    }

    private func allow(consent: Bool) {
        UserDefaults.standard.set(true, forKey: AppModel.cycleAwarenessKey)
        UserDefaults.standard.set("female", forKey: "profile.sex")
        UserDefaults.standard.set(consent, forKey: CycleAwarenessPrefs.coachConsentKey)
    }

    func testTheCoachGetsThePhaseOnlyWithItsOwnConsent() {
        allow(consent: false)
        XCTAssertFalse(makeEngine().readinessBlock().contains("Cycle phase"))
        allow(consent: true)
        XCTAssertTrue(makeEngine().readinessBlock().contains("Cycle phase: period, cycle day 2 (from logged period)"))
    }

    func testAProfileStateSwitchesThePhaseOff() {
        allow(consent: true)
        UserDefaults.standard.set(CycleContext.hormonalContraception.rawValue, forKey: CycleContext.key)
        XCTAssertFalse(makeEngine().readinessBlock().contains("Cycle phase"))
    }

    func testAMaleProfileNeverGetsIt() {
        allow(consent: true)
        UserDefaults.standard.set("male", forKey: "profile.sex")
        XCTAssertFalse(makeEngine().readinessBlock().contains("Cycle phase"))
    }
}
