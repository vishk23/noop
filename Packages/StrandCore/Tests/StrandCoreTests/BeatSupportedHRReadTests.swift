import XCTest
import GRDB
import StrandAnalytics
@testable import StrandCore
import WhoopProtocol
import WhoopStore

/// #84: the stress HR read gates each source by its own registry family and its own R-R, so HR imported
/// without beats keeps every second on a day a WHOOP 4.0 contributes beats. Synthetic data only.
final class BeatSupportedHRReadTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The gate is off by default (#111); these tests describe what it does once switched on.
        HRBeatSupport.setEnabled(true)
    }

    override func tearDownWithError() throws {
        HRBeatSupport.setEnabled(false)
        try? FileManager.default.removeItem(at: dir)
    }

    func testImportedHRWithoutBeatsSurvivesNextToAWhoop4() async throws {
        let store = try await WhoopStore(path: dir.appendingPathComponent("s.sqlite").path)
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        try registry.add(PairedDevice(id: "strap4", brand: "WHOOP", model: "4.0", sourceKind: .liveBLE,
                                      capabilities: [.hr], status: .paired, addedAt: 1, lastSeenAt: 1))
        try registry.setActive("strap4")
        let t0 = 1_800_000_000
        // The strap: one beat a second for its first hour, then 600 s of HR with no beats behind it.
        _ = try await store.insert(Streams(hr: (0..<4200).map { HRSample(ts: t0 + $0, bpm: 95) },
                                           rr: (0..<3600).map { RRInterval(ts: t0 + $0, rrMs: 800) }),
                                   deviceId: "strap4")
        // An imported hour under the canonical id, HR only.
        _ = try await store.insert(Streams(hr: (7200..<10_800).map { HRSample(ts: t0 + $0, bpm: 70) }),
                                   deviceId: MetricResolver.whoopSource)
        let reader = StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"])

        let all = await reader.hrSamples(from: t0, to: t0 + 11_000, limit: 200_000)
        let scored = await reader.beatSupportedHRSamples(from: t0, to: t0 + 11_000, limit: 200_000)

        XCTAssertEqual(all.count, 4200 + 3600)
        XCTAssertEqual(scored.filter { $0.ts >= t0 + 7200 }.count, 3600, "the imported hour is not judged by the strap's beats")
        XCTAssertFalse(scored.contains { $0.ts > t0 + 3600 + HRBeatSupport.windowS && $0.ts < t0 + 4200 },
                       "the strap's beatless seconds are left out")
        XCTAssertEqual(scored.filter { $0.ts < t0 + 3600 }.count, 3600)
    }

    private func whoop4Store() async throws -> (WhoopStore, Int) {
        let store = try await WhoopStore(path: dir.appendingPathComponent("s.sqlite").path)
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        try registry.add(PairedDevice(id: "strap4", brand: "WHOOP", model: "4.0", sourceKind: .liveBLE,
                                      capabilities: [.hr], status: .paired, addedAt: 1, lastSeenAt: 1))
        try registry.setActive("strap4")
        let t0 = 1_800_000_000
        _ = try await store.insert(Streams(hr: (0..<4200).map { HRSample(ts: t0 + $0, bpm: 95) },
                                           rr: (0..<3600).map { RRInterval(ts: t0 + $0, rrMs: 800) }),
                                   deviceId: "strap4")
        return (store, t0)
    }

    /// The coach reads with `limit: Int.max`; the R-R cap derived from it must not overflow (it trapped).
    func testAnUnboundedReadDoesNotOverflow() async throws {
        let (store, t0) = try await whoop4Store()
        let reader = StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"])
        let scored = await reader.beatSupportedHRSamples(from: t0, to: t0 + 5000, limit: Int.max)
        XCTAssertEqual(scored.filter { $0.ts < t0 + 3600 }.count, 3600)
        let rr = await StoreReader.beatWindowRR(store: store, deviceId: "strap4", from: t0, to: t0 + 5000,
                                                hrLimit: Int.max)
        XCTAssertEqual(rr.count, 3600)
    }

    /// Stress caches key on this fingerprint; beats landing alone change which HR seconds count, so they must
    /// move it.
    func testBeatsLandingAloneMoveTheStressFingerprint() async throws {
        let (store, t0) = try await whoop4Store()
        let reader = StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"])
        let before = await reader.hrFingerprintUnion(from: t0, to: t0 + 5000)
        _ = try await store.insert(Streams(rr: (3600..<4200).map { RRInterval(ts: t0 + $0, rrMs: 790) }),
                                   deviceId: "strap4")
        let after = await reader.hrFingerprintUnion(from: t0, to: t0 + 5000)
        XCTAssertNotEqual(before, after)
    }

    /// A model correction changes whether the id is gated, and with it the scored HR: the stress key must move.
    func testAModelCorrectionMovesTheStressFingerprint() async throws {
        let (store, t0) = try await whoop4Store()
        let reader = StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"])
        let before = await reader.hrFingerprintUnion(from: t0, to: t0 + 5000)
        let gatedBefore = await reader.beatSupportedHRSamples(from: t0, to: t0 + 5000, limit: 200_000)
        try DeviceRegistryStore(dbQueue: store.registryWriter).setModel("strap4", model: "5.0")
        let after = await reader.hrFingerprintUnion(from: t0, to: t0 + 5000)
        let gatedAfter = await reader.beatSupportedHRSamples(from: t0, to: t0 + 5000, limit: 200_000)
        XCTAssertLessThan(gatedBefore.count, gatedAfter.count, "the correction changes the scored HR")
        XCTAssertNotEqual(before, after)
    }

    /// The activity refresh and the Effort rescore write the stored Effort through `dayEffort`; gated, it is the
    /// Effort of the beat-supported seconds only, as the full pass stores.
    func testDayEffortIsGatedLikeTheFullPass() {
        let t0 = 1_800_000_000
        // An hour at rest with beats, then two hours at 160 bpm with none behind it.
        let hr = (0..<3600).map { HRSample(ts: t0 + $0, bpm: 60) }
            + (3600..<10_800).map { HRSample(ts: t0 + $0, bpm: 160) }
        let rr = (0..<3600).map { RRInterval(ts: t0 + $0, rrMs: 1000) }
        func effort(_ family: DeviceFamily?) -> Double? {
            DailyAnalysis.dayEffort(hr: hr, gravity: [], restingHR: 60, effortRestingHR: 60, maxHR: 190,
                                    profile: UserProfile(), workoutSpans: [], dismissedBouts: [], strengthLoad: 0,
                                    rr: rr, hrFamily: family)
        }
        let gatedHR = HRBeatSupport.gate(hr: hr, rr: rr, family: .whoop4).hr
        XCTAssertEqual(effort(.whoop4), StrainScorer.strain(gatedHR, maxHR: 190, restingHR: 60,
                                                             lowIntensity: .day(workouts: []), strengthLoad: 0))
        XCTAssertGreaterThan(effort(.whoop5) ?? 0, 0, "the ungated day scores the beatless hours")
        XCTAssertLessThan(effort(.whoop4) ?? 0, effort(.whoop5) ?? 0)
    }

    /// A confirmed session saved without Effort is filled from the band (`fillRecorded`), and the Effort rescore
    /// visits only rows that already carry one. So the fill must read beat-supported HR too: a session whose HR
    /// has no beats behind it gets no Effort, rather than one scored from the beatless seconds.
    func testTheRecordedFillScoresOnlyBeatSupportedHR() async throws {
        for beatsDuring in [false, true] {
            let store = try await WhoopStore(path: dir.appendingPathComponent("f\(beatsDuring).sqlite").path)
            let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
            try registry.add(PairedDevice(id: "strap4", brand: "WHOOP", model: "4.0", sourceKind: .liveBLE,
                                          capabilities: [.hr], status: .paired, addedAt: 1, lastSeenAt: 1))
            try registry.setActive("strap4")
            let start = 1_794_932_442, end = start + 40 * 60
            // An hour before with beats (so the strap has R-R), then the session at 140 bpm.
            let rrEnd = beatsDuring ? end : start - 120
            _ = try await store.insert(Streams(
                hr: (start - 3600 ... end).map { HRSample(ts: $0, bpm: $0 < start ? 60 : 140) },
                rr: stride(from: start - 3600, through: rrEnd, by: 1).map { RRInterval(ts: $0, rrMs: 700) }),
                deviceId: "strap4")
            let saved = WorkoutRow(startTs: start, endTs: end, sport: "Pool Swimming",
                                   source: WorkoutSource.confirmedSuggestionSource, durationS: Double(end - start),
                                   energyKcal: nil, avgHr: 138, maxHr: nil, strain: nil, distanceM: nil,
                                   zonesJSON: nil, notes: nil, steps: nil)
            _ = try await store.upsertWorkouts([saved], deviceId: "strap4")
            // The fill scores against the day's resting heart rate, as `ConfirmedSuggestionEffortFillTests` seeds it.
            _ = try await store.upsertDailyMetrics([
                DailyMetric(day: StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(start))),
                            totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                            disturbances: nil, restingHr: 45, avgHrv: nil, recovery: nil, strain: nil,
                            exerciseCount: nil)], deviceId: "strap4")
            let reader = StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"])
            _ = try await WorkoutHeartRateFills.fillRecorded(reader: reader, from: start - 3600, to: end + 3600,
                                                            maxHR: 190, sex: "male")
            let shown = await WorkoutHeartRateFills.overlay([saved], store: store)
            if beatsDuring {
                XCTAssertNotNil(shown.first?.strain, "a session with beats behind its HR is filled")
            } else {
                XCTAssertNil(shown.first?.strain, "no Effort from beatless seconds")
            }
        }
    }

    /// An hour of WHOOP 4.0 HR with no beats in it, read over `[t0, t0 + 3599]`.
    private func beatlessHourStore(_ name: String) async throws -> (WhoopStore, StoreReader, Int) {
        let store = try await WhoopStore(path: dir.appendingPathComponent("\(name).sqlite").path)
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        try registry.add(PairedDevice(id: "strap4", brand: "WHOOP", model: "4.0", sourceKind: .liveBLE,
                                      capabilities: [.hr], status: .paired, addedAt: 1, lastSeenAt: 1))
        try registry.setActive("strap4")
        let t0 = 1_800_000_000
        _ = try await store.insert(Streams(hr: (0..<3600).map { HRSample(ts: t0 + $0, bpm: 120) }), deviceId: "strap4")
        return (store, StoreReader(store: store, activeDeviceId: "strap4", registeredWhoopIds: ["strap4"]), t0)
    }

    /// A beat an hour outside the read flips "this strap records beats", and with it every second of the
    /// read. The stress key must see that wider answer, not only the window's own beats.
    func testABeatOutsideTheWindowThatFlipsTheGateMovesTheStressFingerprint() async throws {
        let (store, reader, t0) = try await beatlessHourStore("outside")
        let keptBefore = await reader.beatSupportedHRSamples(from: t0, to: t0 + 3599, limit: 200_000)
        let before = await reader.hrFingerprintUnion(from: t0, to: t0 + 3599)
        _ = try await store.insert(Streams(rr: [RRInterval(ts: t0 - 3600, rrMs: 800)]), deviceId: "strap4")
        let keptAfter = await reader.beatSupportedHRSamples(from: t0, to: t0 + 3599, limit: 200_000)
        let after = await reader.hrFingerprintUnion(from: t0, to: t0 + 3599)
        XCTAssertEqual(keptBefore.count, 3600, "no beats anywhere: the strap is not taken to record beats")
        XCTAssertEqual(keptAfter.count, 0, "beats around the read: the beatless hour is gated")
        XCTAssertNotEqual(before, after)
    }

    /// A quarantined beat (`tsSuspect`) is filtered by every scoring R-R read, so it is no evidence that the
    /// strap records beats; quarantining one moves the key.
    func testAQuarantinedBeatIsNoEvidenceOfBeats() async throws {
        let (store, reader, t0) = try await beatlessHourStore("quarantine")
        try await store.registryWriter.write { db in
            try db.execute(sql: """
                INSERT INTO rrInterval (deviceId, ts, rrMs, seq, ord, srcChannel, tsSuspect)
                VALUES ('strap4', ?, 800, 0, 0, NULL, 1)
                """, arguments: [t0 - 3600])
        }
        let kept = await reader.beatSupportedHRSamples(from: t0, to: t0 + 3599, limit: 200_000)
        XCTAssertEqual(kept.count, 3600, "only a quarantined beat nearby: the HR is kept")
        let rr = await StoreReader.beatWindowRR(store: store, deviceId: "strap4", from: t0 - 7200, to: t0,
                                                hrLimit: 200_000)
        XCTAssertTrue(rr.isEmpty, "the scoring read returns no usable beat")
        let recordedBefore = await StoreReader.recordsBeats(store: store, deviceId: "strap4", from: t0, to: t0 + 3599)
        XCTAssertFalse(recordedBefore)
        // The same beat un-quarantined is evidence, and the key moves with it.
        let before = await reader.hrFingerprintUnion(from: t0, to: t0 + 3599)
        try await store.registryWriter.write { db in
            try db.execute(sql: "UPDATE rrInterval SET tsSuspect = NULL WHERE deviceId = 'strap4'")
        }
        let after = await reader.hrFingerprintUnion(from: t0, to: t0 + 3599)
        XCTAssertNotEqual(before, after)
        let keptAfter = await reader.beatSupportedHRSamples(from: t0, to: t0 + 3599, limit: 200_000)
        XCTAssertEqual(keptAfter.count, 0)
    }

    /// A stored day is reused while `analysisInputRevision` over its read window holds. Every beat the day's gate
    /// reads must therefore move that revision: a beat the next afternoon must neither be read nor be able to
    /// change the day (it flipped an hour of HR from kept to dropped with the revision unchanged).
    func testEveryBeatTheDayGateReadsMovesTheDayRevision() async throws {
        let (store, _, _) = try await beatlessHourStore("revision")
        let dayStart = 1_750_515_200 / 86_400 * 86_400 + 21 * 3600   // local midnight at UTC+3
        let from = dayStart - StreamReadCap.lookbackSeconds, to = dayStart + 86_400
        let span = DailyAnalysis.dayBeatEvidenceSpan(from: from, to: to)
        XCTAssertFalse(span.contains(dayStart + 36 * 3600), "the next afternoon is outside the day's evidence")
        for ts in [span.lowerBound, span.upperBound, dayStart + 3600] {
            let before = try await store.analysisInputRevision(deviceId: "strap4", from: from, to: to)
            _ = try await store.insert(Streams(rr: [RRInterval(ts: ts, rrMs: 800)]), deviceId: "strap4")
            let after = try await store.analysisInputRevision(deviceId: "strap4", from: from, to: to)
            XCTAssertNotEqual(before, after, "a beat at \(ts) inside the evidence span moves the revision")
        }
        let before = try await store.analysisInputRevision(deviceId: "strap4", from: from, to: to)
        _ = try await store.insert(Streams(rr: [RRInterval(ts: span.upperBound + 1, rrMs: 800)]), deviceId: "strap4")
        let after = try await store.analysisInputRevision(deviceId: "strap4", from: from, to: to)
        XCTAssertEqual(before, after, "the span ends where the revision's days end")
        // A UTC+0 day ends on a UTC midnight: the span then ends there too, not 30 s into the next day.
        let utcDay = 1_750_464_000
        XCTAssertEqual(DailyAnalysis.dayBeatEvidenceSpan(from: utcDay, to: utcDay + 86_400 - 1).upperBound,
                       utcDay + 86_399)
    }
}
