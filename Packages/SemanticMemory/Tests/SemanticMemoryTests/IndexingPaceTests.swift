import XCTest
@testable import SemanticMemory

final class IndexingPaceTests: XCTestCase {
    private func conditions(_ context: IndexingConditions.Context = .foreground, charging: Bool = false,
                            battery: Double? = 0.8, lowPower: Bool = false,
                            thermal: IndexingConditions.Thermal = .nominal) -> IndexingConditions {
        IndexingConditions(context: context, isCharging: charging, batteryLevel: battery,
                           isLowPowerMode: lowPower, thermal: thermal)
    }

    func testOnTheChargerItRunsFullyEvenInLowPowerModeAndOnLowBattery() {
        let pace = IndexingPace.decide(conditions(.chargingWindow, charging: true, battery: 0.1, lowPower: true),
                                       processorCount: 6)
        XCTAssertEqual(pace, .run(threads: 4, batchSize: 16, pauseMilliseconds: 0))
    }

    func testWarmthBrakesOnTheChargerAndStopsWhenSerious() {
        XCTAssertEqual(IndexingPace.decide(conditions(charging: true, thermal: .fair), processorCount: 6),
                       .run(threads: 2, batchSize: 16, pauseMilliseconds: 500))
        XCTAssertEqual(IndexingPace.decide(conditions(charging: true, thermal: .serious), processorCount: 6),
                       .stop(.tooWarm))
        XCTAssertEqual(IndexingPace.decide(conditions(thermal: .critical), processorCount: 6), .stop(.tooWarm))
    }

    func testOffTheChargerDailyUseIsThrottledNotStopped() {
        XCTAssertEqual(IndexingPace.decide(conditions(), processorCount: 6),
                       .run(threads: 1, batchSize: 4, pauseMilliseconds: 1_500))
    }

    func testAUserStartedBuildRunsSteadierThanBackgroundUse() {
        XCTAssertEqual(IndexingPace.decide(conditions(.userStarted), processorCount: 6),
                       .run(threads: 2, batchSize: 8, pauseMilliseconds: 250))
    }

    func testLowPowerModeAndLowBatteryStopWorkOffTheCharger() {
        XCTAssertEqual(IndexingPace.decide(conditions(lowPower: true), processorCount: 6), .stop(.lowPowerMode))
        XCTAssertEqual(IndexingPace.decide(conditions(battery: 0.29), processorCount: 6), .stop(.lowBattery))
        XCTAssertEqual(IndexingPace.decide(conditions(battery: 0.30), processorCount: 6),
                       .run(threads: 1, batchSize: 4, pauseMilliseconds: 1_500))
        // An unknown level is not read as low.
        XCTAssertEqual(IndexingPace.decide(conditions(battery: nil), processorCount: 6),
                       .run(threads: 1, batchSize: 4, pauseMilliseconds: 1_500))
    }

    func testThreadsNeverExceedTheProcessor() {
        XCTAssertEqual(IndexingPace.decide(conditions(charging: true), processorCount: 1),
                       .run(threads: 1, batchSize: 16, pauseMilliseconds: 0))
    }
}
