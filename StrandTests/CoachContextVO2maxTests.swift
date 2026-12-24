import XCTest
import WhoopStore
import StrandAnalytics
@testable import Strand

/// Pins that the chat context quotes the VO₂max the screens show (`CardioEvidence.display`): the measured value
/// (`MeasuredVO2`, phase 3 Q31), never NOOP's weekly estimate, which stays in the Lab.
@MainActor
final class CoachContextVO2maxTests: XCTestCase {

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "profile.waistCm")
        super.tearDown()
    }

    private func makeEngine() -> AICoachEngine {
        let repo = Repository(deviceId: "test-vo2max-\(UUID().uuidString)")
        repo.days = (1...7).map {
            DailyMetric(day: "2026-01-0\($0)", totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                        lightMin: nil, disturbances: nil, restingHr: 55, avgHrv: nil, recovery: nil,
                        strain: nil, exerciseCount: nil)
        }
        return AICoachEngine(repo: repo)
    }

    private func display(appleDay: String?, manual: (day: String, value: Double)? = nil) -> VO2maxDisplay {
        let estimates = [VO2maxReading(day: "2026-01-06", value: 52, segment: "vo2max_est")]
        let apple = appleDay.map { [VO2maxReading(day: $0, value: 41.2, segment: Repository.appleHealthSource)] } ?? []
        return CardioEvidence.display(estimates: estimates, apple: apple, manual: manual, through: "2026-01-07")
    }

    func testTheEstimateIsNeverQuoted() {
        ProfileStore().waistCm = 0
        let engine = makeEngine()
        engine.vo2maxDisplay = display(appleDay: nil)
        let context = engine.buildContext()
        XCTAssertFalse(context.contains("VO2max: "))
        XCTAssertFalse(context.contains("52.0"))
    }

    /// The date stays; the "watch reads low" note stays out while `MeasuredVO2.watchNoteVerified` is false
    /// (Training Load plan §9.6: the direction of the deviation is not confirmed by a source).
    func testAnAppleReadingKeepsItsDateAndClaimsNoUnverifiedNote() {
        let engine = makeEngine()
        engine.vo2maxDisplay = display(appleDay: "2025-11-20")
        let context = engine.buildContext()
        if MeasuredVO2.watchNoteVerified {
            XCTAssertTrue(context.contains("VO2max: 41.2 ml/kg/min (Apple Watch, measured 2025-11-20; Watch readings tend"))
        } else {
            XCTAssertTrue(context.contains("VO2max: 41.2 ml/kg/min (Apple Watch, measured 2025-11-20)"))
            XCTAssertFalse(context.contains("tend to read"))
        }
    }

    func testAnEnteredValueLeadsWithAppleBesideIt() {
        let engine = makeEngine()
        engine.vo2maxDisplay = display(appleDay: "2025-11-20", manual: ("2025-12-01", 47))
        let context = engine.buildContext()
        XCTAssertTrue(context.contains("VO2max: 47.0 ml/kg/min (entered from a test on 2025-12-01)"))
        XCTAssertTrue(context.contains("Apple Watch VO2max last measured 41.2 ml/kg/min on 2025-11-20"))
    }

    func testNoReadingMeansNoVO2maxLine() {
        let engine = makeEngine()
        engine.vo2maxDisplay = nil
        XCTAssertFalse(engine.buildContext().contains("VO2max: "))
    }
}
