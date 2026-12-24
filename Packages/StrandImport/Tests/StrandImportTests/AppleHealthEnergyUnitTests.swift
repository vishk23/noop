import XCTest
@testable import StrandImport

/// Energy exported in kilojoules (a phone set to kJ) is converted to kcal, never taken as kcal.
final class AppleHealthEnergyUnitTests: XCTestCase {
    private func energy(_ type: String, _ value: Double, unit: String, source: String) -> HealthSample {
        let day = Fixtures.utc(2024, 3, 3, 10, 0, 0)
        return HealthSample(type: type, value: value, valueString: String(value), unit: unit,
                            start: day, end: day, tzOffsetMin: 0, sourceName: source)
    }

    func testKilojouleRecordsBecomeKcal() throws {
        let daily = AppleHealthAggregator.daily(samples: [
            energy("ActiveEnergyBurned", 418.4, unit: "kJ", source: "Watch"),
            energy("BasalEnergyBurned", 4184, unit: "kJ", source: "Watch"),
            energy("ActiveEnergyBurned", 50, unit: "kcal", source: "Watch"),
        ])
        let day = try XCTUnwrap(daily.first { $0.day == "2024-03-03" })
        XCTAssertEqual(try XCTUnwrap(day.activeKcal), 150, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(day.basalKcal), 1000, accuracy: 1e-9)
    }

    func testKilojouleWorkoutTotalsBecomeKcal() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <HealthData>
         <Workout workoutActivityType="HKWorkoutActivityTypeRunning" duration="45" durationUnit="min" sourceName="Watch" startDate="2024-01-02 16:00:00 +0000" endDate="2024-01-02 16:45:00 +0000">
          <WorkoutStatistics type="HKQuantityTypeIdentifierActiveEnergyBurned" startDate="2024-01-02 16:00:00 +0000" endDate="2024-01-02 16:45:00 +0000" sum="2092" unit="kJ"/>
         </Workout>
         <Workout workoutActivityType="HKWorkoutActivityTypeWalking" duration="30" durationUnit="min" totalEnergyBurned="836.8" totalEnergyBurnedUnit="kJ" sourceName="Watch" startDate="2024-01-03 16:00:00 +0000" endDate="2024-01-03 16:30:00 +0000"/>
        </HealthData>
        """
        let r = try AppleHealthImporter().importXML(data: Data(xml.utf8))
        let byType = Dictionary(uniqueKeysWithValues: r.workouts.map { ($0.activityType, $0) })
        XCTAssertEqual(try XCTUnwrap(byType["Running"]?.energyKcal), 500, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(byType["Walking"]?.energyKcal), 200, accuracy: 1e-9)
    }
}
