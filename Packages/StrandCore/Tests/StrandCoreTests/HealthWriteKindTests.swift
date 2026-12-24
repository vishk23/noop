import XCTest
import StrandCore

final class HealthWriteKindTests: XCTestCase {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "HealthWriteKindTests-\(UUID().uuidString)")! }

    func testEverythingButStepsIsWrittenUntilTheWearerChooses() {
        let store = defaults()
        XCTAssertEqual(HealthWriteKind.allCases.filter { !$0.isOn(in: store) }, [.steps])
    }

    func testAChoiceHoldsInBothDirections() {
        let store = defaults()
        store.set(true, forKey: HealthWriteKind.steps.storageKey)
        store.set(false, forKey: HealthWriteKind.sleep.storageKey)
        XCTAssertTrue(HealthWriteKind.steps.isOn(in: store))
        XCTAssertFalse(HealthWriteKind.sleep.isOn(in: store))
        XCTAssertTrue(HealthWriteKind.heartRate.isOn(in: store))
    }

    func testTheStoredNamesNeverChange() {
        XCTAssertEqual(HealthWriteKind.allCases.map(\.storageKey),
                       ["sleep", "heartRate", "vitals", "workouts", "weight", "steps"].map { "health.write.\($0)" })
    }
}
