import XCTest
import WhoopProtocol
import WhoopStore
import StrandAnalytics
@testable import StrandCore

/// A corrected night over heart rate with no motion (`EditedSleepHeal.restage`).
///
/// 2026-12-09: a WHOOP MG whose history offload had stopped two days earlier stored only live heart rate and
/// R-R. The day scan staged the night from heart rate alone (#1801) but only from 04:43; the wearer moved the
/// bed time back to 23:30, the restage refused for want of gravity, and the reclip called the 5 h 13 min the
/// old window never covered awake. Sleep score 30 for a night the wearer's watch showed as sleep throughout.
final class EditedSleepHealHROnlyTests: XCTestCase {
    private let strap = "my-whoop"
    private let computed = "my-whoop-noop"
    private let bed = 1_700_000_000
    private var detectedStart: Int { bed + 5 * 3_600 }
    private var wake: Int { bed + 7 * 3_600 }

    /// A sleeping heart rate at 1 Hz with the R-R it implies: low, slowly varying, no motion stream at all.
    private func sleepingStreams(from: Int, to: Int) -> Streams {
        var hr: [HRSample] = [], rr: [RRInterval] = []
        for t in from..<to {
            let phase = Double(t - from) / 5_400.0 * 2 * .pi
            let bpm = 56.0 + 3.0 * sin(phase) + Double((t * 7) % 3) - 1.0
            hr.append(HRSample(ts: t, bpm: Int(bpm.rounded())))
            rr.append(RRInterval(ts: t, rrMs: Int((60_000.0 / bpm).rounded()) + (t % 5) * 6 - 12))
        }
        return Streams(hr: hr, rr: rr)
    }

    private func detectedNight() -> CachedSleepSession {
        CachedSleepSession(startTs: detectedStart, endTs: wake, efficiency: 1.0, restingHr: nil, avgHrv: nil,
                           stagesJSON: "[{\"start\":\(detectedStart),\"end\":\(wake),\"stage\":\"light\"}]")
    }

    private func wakeMinutes(_ json: String?, from: Int, to: Int) -> Int {
        AnalyticsEngine.decodeStages(json).filter { $0.stage == "wake" }
            .map { max(0, min($0.end, to) - max($0.start, from)) }.reduce(0, +) / 60
    }

    func testAnEarlierBedTimeOverHeartRateWithoutMotionIsStagedNotCalledAwake() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.insert(sleepingStreams(from: bed - 3_600, to: wake + 600), deviceId: strap)
        let night = detectedNight()
        _ = try await store.upsertSleepSessions([night], deviceId: computed)
        let staging = EditedSleepHeal.Staging(method: .v3, motionAwareWake: false)

        let result = await SleepNightEdit.editTimes(
            store: store, ownerIds: [computed, strap], group: [night], newStartTs: bed, newEndTs: wake,
            now: wake + 3_600,
            restage: { start, end in
                await EditedSleepHeal.restage(store: store, deviceId: self.strap, start: start, end: end,
                                              staging: staging)
            })
        guard case .success = result else { return XCTFail("expected a correction, got \(result)") }
        let rows = try await store.sleepSessions(deviceId: computed, from: detectedStart - 10,
                                                 to: detectedStart + 10, limit: 4)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.effectiveStartTs, bed)
        let added = wakeMinutes(row.stagesJSON, from: bed, to: detectedStart)
        XCTAssertLessThan(added, 60,
                          "the five hours the bed time added carry heart rate and must be staged, not called awake")
    }

    func testAWindowWithNeitherMotionNorHeartRateIsStillRefused() async throws {
        let store = try await WhoopStore.inMemory()
        let staging = EditedSleepHeal.Staging(method: .v3, motionAwareWake: false)
        let stages = await EditedSleepHeal.restage(store: store, deviceId: strap, start: bed, end: wake,
                                                   staging: staging)
        XCTAssertNil(stages, "no raw at all keeps the stored stages")
    }

    func testHeartRateInFewerThanHalfTheMinutesIsRefused() async throws {
        let store = try await WhoopStore.inMemory()
        // Two hours of heart rate in a seven-hour window: too thin to stage the rest from.
        try await store.insert(sleepingStreams(from: bed, to: bed + 2 * 3_600), deviceId: strap)
        let staging = EditedSleepHeal.Staging(method: .v3, motionAwareWake: false)
        let stages = await EditedSleepHeal.restage(store: store, deviceId: strap, start: bed, end: wake,
                                                   staging: staging)
        XCTAssertNil(stages)
    }
}
