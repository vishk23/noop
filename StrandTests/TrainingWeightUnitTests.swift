import XCTest
@testable import Strand

@MainActor
final class TrainingWeightUnitTests: XCTestCase {
    func testUnsetUnitFollowsTheAppUnitSystem() {
        // An Imperial wearer who never opened Settings › Training saw "0 kg" in the workout header.
        XCTAssertEqual(TrainingPreferences.resolveWeightUnit(storedRaw: "",
                                                             systemRaw: UnitSystem.imperial.rawValue), .pounds)
        XCTAssertEqual(TrainingPreferences.resolveWeightUnit(storedRaw: "",
                                                             systemRaw: UnitSystem.metric.rawValue), .kilograms)
        XCTAssertEqual(TrainingPreferences.resolveWeightUnit(storedRaw: "", systemRaw: ""), .kilograms)
        XCTAssertEqual(TrainingWeightUnit.kilograms.symbol, "kg")
    }

    func testExplicitTrainingChoiceWinsOverTheUnitSystem() {
        XCTAssertEqual(TrainingPreferences.resolveWeightUnit(storedRaw: TrainingWeightUnit.kilograms.rawValue,
                                                             systemRaw: UnitSystem.imperial.rawValue), .kilograms)
        XCTAssertEqual(TrainingPreferences.resolveWeightUnit(storedRaw: TrainingWeightUnit.pounds.rawValue,
                                                             systemRaw: UnitSystem.metric.rawValue), .pounds)
    }

    func testPoundsRoundTripThroughCanonicalKilograms() {
        let stored = TrainingPreferences.kilograms(fromDisplay: 225, unit: .pounds)
        XCTAssertEqual(stored, 225 / UnitFormatter.poundsPerKilogram, accuracy: 0.000_001)
        XCTAssertEqual(TrainingPreferences.displayWeight(stored, unit: .pounds), 225,
                       accuracy: 0.000_001)
    }

    func testNativeFivePoundIncrementIsStoredAsKilograms() {
        XCTAssertEqual(TrainingPreferences.defaultImperialWeightIncrementKg,
                       5 / UnitFormatter.poundsPerKilogram, accuracy: 0.000_001)
        XCTAssertEqual(TrainingPreferences.formattedWeight(
            TrainingPreferences.defaultImperialWeightIncrementKg, unit: .pounds), "5 lb")
    }

    func testConvertedPoundSummariesDoNotShowNoisyHundredths() {
        XCTAssertEqual(TrainingPreferences.formattedWeight(127.5, unit: .pounds), "281.1 lb")
        XCTAssertEqual(TrainingPreferences.formattedWeight(12.25, unit: .kilograms), "12.25 kg")
    }

    func testVolumeIsRoundedInTheUnitItIsShownIn() {
        XCTAssertEqual(TrainingPreferences.formattedVolume(127.5, unit: .pounds), "281 lb")
        XCTAssertEqual(TrainingPreferences.formattedVolume(412.6, unit: .kilograms), "413 kg")
    }
}
