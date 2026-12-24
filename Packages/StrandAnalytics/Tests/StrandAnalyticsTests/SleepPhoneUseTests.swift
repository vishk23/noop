import XCTest
@testable import StrandAnalytics
import WhoopProtocol

/// A phone unlocked and in use is a wearer who is awake. The strap reads someone lying still with a phone as
/// asleep, so a night used to keep sleep through a 3 am scroll and to end only when the wearer got up, not
/// when they picked up the phone in bed.
final class SleepPhoneUseTests: XCTestCase {
    private let ref = 1_749_513_600
    private func at(_ h: Double) -> Int { ref + Int(h * 3600) }
    private func seg(_ a: Double, _ b: Double, _ stage: String) -> StageSegment {
        StageSegment(start: at(a), end: at(b), stage: stage)
    }
    private func wakeSeconds(_ stages: [StageSegment], _ a: Double, _ b: Double) -> Int {
        stages.filter { $0.stage == "wake" }.reduce(0) { sum, s in
            sum + max(0, min(s.end, at(b)) - max(s.start, at(a)))
        }
    }

    // MARK: - Pairing unlock and lock events

    func testAnUnlockClosesAtTheNextLock() {
        let spans = PhoneUse.spans([PhoneUseEvent(ts: at(3), unlocked: true),
                                    PhoneUseEvent(ts: at(3.25), unlocked: false)], windowEnd: at(12))
        XCTAssertEqual(spans.map(\.start), [at(3)])
        XCTAssertEqual(spans.map(\.end), [at(3.25)])
    }

    func testAnUnlockWithNoLockCountsOnlyAShortUse() {
        let spans = PhoneUse.spans([PhoneUseEvent(ts: at(3), unlocked: true)], windowEnd: at(12))
        XCTAssertEqual(spans.map(\.start), [at(3)])
        XCTAssertEqual(spans.map(\.end), [at(3) + PhoneUse.unpairedUnlockSec])
    }

    func testAMissedLockCannotMarkHoursAwake() {
        let spans = PhoneUse.spans([PhoneUseEvent(ts: at(1), unlocked: true),
                                    PhoneUseEvent(ts: at(6), unlocked: false)], windowEnd: at(12))
        XCTAssertEqual(spans.map(\.end), [at(1) + PhoneUse.maxSpanSec])
    }

    func testALockWithNoUnlockBeforeItIsIgnored() {
        let spans = PhoneUse.spans([PhoneUseEvent(ts: at(3), unlocked: false)], windowEnd: at(12))
        XCTAssertTrue(spans.isEmpty)
    }

    func testEventsNeedNotBeSorted() {
        let spans = PhoneUse.spans([PhoneUseEvent(ts: at(3.25), unlocked: false),
                                    PhoneUseEvent(ts: at(3), unlocked: true)], windowEnd: at(12))
        XCTAssertEqual(spans.map(\.start), [at(3)])
        XCTAssertEqual(spans.map(\.end), [at(3.25)])
    }

    // MARK: - Applying phone use to a staged night

    func testNoPhoneUseLeavesTheNightAsItWas() {
        let stages = [seg(23, 31, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31), phoneUse: [])
        XCTAssertEqual(out.end, at(31))
        XCTAssertEqual(out.stages, stages)
    }

    func testPhoneUseInTheNightIsAwakeAndTheNightGoesOn() {
        let stages = [seg(23, 31, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31),
                                            phoneUse: [(start: at(27), end: at(27) + 20 * 60)])
        XCTAssertEqual(out.end, at(31), "sleep after the phone was put away still counts")
        XCTAssertEqual(wakeSeconds(out.stages, 27, 28), 20 * 60)
        XCTAssertEqual(wakeSeconds(out.stages, 23, 27), 0)
    }

    func testPhoneUseInBedInTheMorningEndsTheSleep() {
        // Asleep until the strap's run ends at 7:40, but the phone was picked up at 7:00 and the wearer lay
        // still with it: the night ends at 7:00.
        let stages = [seg(23, 31 + 40.0 / 60, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31 + 40.0 / 60),
                                            phoneUse: [(start: at(31), end: at(31.5))])
        XCTAssertEqual(out.end, at(31))
        XCTAssertEqual(out.stages.last?.end, at(31))
        XCTAssertEqual(wakeSeconds(out.stages, 23, 31), 0)
    }

    func testAPhoneGlanceBeforeFallingAsleepAgainDoesNotEndTheNight() {
        let stages = [seg(23, 31.5, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31.5),
                                            phoneUse: [(start: at(30.5), end: at(30.5) + 5 * 60)])
        XCTAssertEqual(out.end, at(31.5))
    }

    func testPhoneUseBeforeFallingAsleepKeepsTheBedtime() {
        let stages = [seg(23, 23.5, "wake"), seg(23.5, 31, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31),
                                            phoneUse: [(start: at(23.1), end: at(23.4))])
        XCTAssertEqual(out.stages.first?.start, at(23))
        XCTAssertEqual(out.end, at(31))
    }

    func testPhoneUseOutsideTheNightChangesNothing() {
        let stages = [seg(23, 31, "light")]
        let out = SleepStager.applyPhoneUse(stages, start: at(23), end: at(31),
                                            phoneUse: [(start: at(20), end: at(21)), (start: at(32), end: at(33))])
        XCTAssertEqual(out.end, at(31))
        XCTAssertEqual(out.stages, stages)
    }

    // MARK: - Through the detector

    func testDetectorEndsAStillMorningAtThePhone() {
        // Still from 23:00 to 8:00 with a sleeping heart rate; the phone was in use from 7:00 to 8:00.
        let g = (at(22)..<at(23)).enumerated().map { GravitySample(ts: $0.element, x: Double($0.offset % 2) * 0.5, y: 0, z: 1) }
            + (at(23)..<at(32)).map { GravitySample(ts: $0, x: 0, y: 0, z: 1) }
            + (at(32)..<at(33)).enumerated().map { GravitySample(ts: $0.element, x: Double($0.offset % 2) * 0.5, y: 0, z: 1) }
        let h = (at(22)..<at(23)).map { HRSample(ts: $0, bpm: 72) }
            + (at(23)..<at(32)).map { HRSample(ts: $0, bpm: 52) }
            + (at(32)..<at(33)).map { HRSample(ts: $0, bpm: 75) }
        let without = SleepStager.detectSleep(hr: h, gravity: g)
        XCTAssertEqual(without.count, 1)
        XCTAssertGreaterThan(without[0].end, at(31.5), "without the phone the still hour reads as sleep")
        let with = SleepStager.detectSleep(hr: h, gravity: g, phoneUse: [(start: at(31), end: at(32))])
        XCTAssertEqual(with.count, 1)
        XCTAssertLessThanOrEqual(with[0].end, at(31))
    }

    // MARK: - After later passes over the night

    func testASessionReadAgainKeepsThePhoneUseAwake() {
        // A later pass (the motion-aware wake refinement) can turn a still wake stretch back into light sleep.
        // Reading the phone use into the finished session again restores it and recomputes the efficiency.
        let session = SleepSession(start: at(23), end: at(31), efficiency: 1.0, stages: [seg(23, 31, "light")],
                                   restingHR: 50, avgHRV: 60)
        let out = SleepStager.applyPhoneUse(to: session, phoneUse: [(start: at(27), end: at(27.5))])
        XCTAssertEqual(out.end, at(31))
        XCTAssertEqual(wakeSeconds(out.stages, 27, 28), 30 * 60)
        XCTAssertEqual(out.efficiency, 7.5 / 8, accuracy: 0.001)
        XCTAssertEqual(out.restingHR, 50)
    }

    func testASessionWithNoPhoneUseIsReturnedAsItWas() {
        let session = SleepSession(start: at(23), end: at(31), efficiency: 0.9, stages: [seg(23, 31, "light")],
                                   restingHR: 50, avgHRV: 60)
        XCTAssertEqual(SleepStager.applyPhoneUse(to: session, phoneUse: []), session)
    }
}
