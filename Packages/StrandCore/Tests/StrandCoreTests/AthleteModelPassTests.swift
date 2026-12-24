import XCTest
import GRDB
import StrandAnalytics
import StrandTraining
import WhoopStore
@testable import StrandCore

/// The athlete model's daily step: it reads the store, writes one `athleteProfile` row a day (GRDB v117), skips a
/// second run on the same day unless forced (the rebuild), and its readers get the profile back unchanged.
final class AthleteModelPassTests: XCTestCase {

    private struct Envelope: Encodable { let timeline: WorkoutRecordingTimeline }

    /// A 45-minute run at 3 m/s recorded with 1 km splits and heart rate every 5 s.
    private func recordedRun() -> WorkoutRecordingTimeline {
        var timeline = WorkoutRecordingTimeline(splitLengthM: 1_000)
        for second in stride(from: 0.0, through: 2_700, by: 5) {
            timeline.recordDistance(second * 3, at: second, segment: 0)
            if second > 0 { timeline.recordHeartRate(140, at: second) }
        }
        return timeline
    }

    func testV117AddsTheAthleteProfileTable() async throws {
        let store = try await WhoopStore.inMemory()
        let columns = try await store.registryWriter.read { try $0.columns(in: "athleteProfile").map(\.name) }
        XCTAssertEqual(columns, ["day", "json", "computedAt"])
        let migrations = try await store.registryWriter.read {
            try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations")
        }
        XCTAssertTrue(migrations.contains("v117-athlete-profile"))
    }

    func testRunStoresTodaysProfileOnceAndTheRebuildComputesItAgain() async throws {
        let store = try await WhoopStore.inMemory()
        let now = Date()
        let start = Int(now.timeIntervalSince1970) - 3 * 86_400
        let row = WorkoutRow(startTs: start, endTs: start + 2_700, sport: "Running", source: "noop-recorded",
                             durationS: 2_700, energyKcal: nil, avgHr: 140, maxHr: 150, strain: nil, distanceM: 8_100,
                             zonesJSON: nil, notes: nil, steps: nil)
        let payload = String(decoding: try JSONEncoder().encode([Envelope(timeline: recordedRun())]), as: UTF8.self)
        try await store.saveWorkoutRecording(row, deviceId: "A", payloadJSON: payload)
        let session = UnifiedTrainingSession(id: "s1", kind: .endurance, row: row, components: [],
                                             fusionOrigin: "test")
        let fusion = TrainingSessionFusionResult(sessions: [session], ambiguous: [], generatedLinks: [])
        let reader = StoreReader(store: store, activeDeviceId: "A", registeredWhoopIds: ["A"])
        let today = StoreReader.localDayKey(now)

        let needsBefore = await AthleteModelPass.needsRun(store: store, today: today)
        XCTAssertTrue(needsBefore)
        let first = await AthleteModelPass.run(reader: reader, sessions: fusion,
                                               maxHeartRate: MaxHeartRate.resolve(override: 190, age: 40),
                                               enteredVO2max: (day: today, value: 50), sex: "female", now: now)
        let profile = try XCTUnwrap(first)
        XCTAssertEqual(profile.computedFor, today)
        XCTAssertEqual(profile.sex, .female)
        XCTAssertEqual(profile.longestRecentMinutes[.running], 45)
        XCTAssertEqual(profile.recentRunMinutesPerWeek, 11)
        XCTAssertEqual(profile.maxHeartRate?.basis, .measured)
        XCTAssertEqual(profile.vo2max?.value, 50)
        XCTAssertEqual(profile.vo2max?.basis, .measured)
        XCTAssertNil(profile.criticalSpeed, "one easy run is no critical speed")
        // The recording's splits and heart rate reached the model: a steady 45-minute run has no drift.
        XCTAssertEqual(profile.aerobicDecoupling?.value ?? -1, 0, accuracy: 1e-6)

        let needsAfter = await AthleteModelPass.needsRun(store: store, today: today)
        XCTAssertFalse(needsAfter)
        let second = await AthleteModelPass.run(reader: reader, sessions: fusion,
                                                maxHeartRate: MaxHeartRate.resolve(override: 190, age: 40),
                                                enteredVO2max: nil, sex: "female", now: now)
        XCTAssertNil(second, "a second pass on the same day computes nothing")
        let forced = await AthleteModelPass.run(reader: reader, sessions: fusion,
                                                maxHeartRate: MaxHeartRate.resolve(override: 190, age: 40),
                                                enteredVO2max: nil, sex: "female", now: now, force: true)
        XCTAssertNotNil(forced, "the rebuild computes again")
        let stored = await AthleteModelPass.latest(store: store)
        XCTAssertEqual(stored, forced)
        XCTAssertNil(stored?.vo2max, "the forced run replaced the row")
        let none = await AthleteModelPass.latest(store: store, onOrBefore: "2000-01-01")
        XCTAssertNil(none)
    }

    func testTheStoredJSONRoundTripsEveryField() throws {
        let profile = AthleteProfile(
            oneRepMax: ["anatomy:bench": StudioEstimate(value: 100, low: 95, high: 105, basis: .personal, observations: 4)],
            strengthGainPerWeek: StudioEstimate(value: 0.005, basis: .population),
            volumeTolerance: [.chest: StudioEstimate(value: 13, low: 10, high: 16, basis: .population)],
            experience: .intermediate,
            criticalSpeed: StudioEstimate(value: 3.8, low: 3.6, high: 4.0, basis: .personal, observations: 4),
            recentRunMinutesPerWeek: 120, longestRecentMinutes: [.running: 75],
            recoveryHours: [.heavyLowerBody: StudioEstimate(value: 60, basis: .population)],
            adherenceByWeekday: [.monday: StudioEstimate(value: 0.8, basis: .personal, observations: 6)],
            usualStartByWeekday: [.monday: 420], computedFor: "2026-12-10", sex: .male)
        let json = try XCTUnwrap(AthleteModelPass.encode(profile))
        XCTAssertEqual(AthleteModelPass.decode(json), profile)
        XCTAssertTrue(json.contains("\"version\":\(AthleteModelPass.formatVersion)"))
    }

    func testTraceFollowsTheSplitsAndBreaksAtAnInterruption() {
        var timeline = WorkoutRecordingTimeline(splitLengthM: 1_000)
        for second in stride(from: 0.0, through: 1_000, by: 10) { timeline.recordDistance(second * 3, at: second, segment: 0) }
        // A lost signal: the next fixes belong to a new segment; the split it falls in is interrupted.
        for second in stride(from: 1_100.0, through: 2_100, by: 10) {
            timeline.recordDistance(3_000 + (second - 1_100) * 3, at: second, segment: 1)
        }
        let trace = AthleteModelPass.trace(timeline)
        XCTAssertEqual(trace.first?.seconds ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(trace.filter { $0.segment == 0 }.count, 4, "0, 1, 2 and 3 km")
        XCTAssertGreaterThan(Set(trace.map(\.segment)).count, 1)
        XCTAssertEqual(trace.map(\.distanceM), trace.map(\.distanceM).sorted())
    }

    func testFamiliesComeFromStableSportKeys() {
        XCTAssertEqual(AthleteModelPass.family(sport: "Running", kind: .endurance), .running)
        XCTAssertEqual(AthleteModelPass.family(sport: "treadmill_run", kind: .endurance), .running)
        XCTAssertEqual(AthleteModelPass.family(sport: "Walking", kind: .endurance), .walking)
        XCTAssertEqual(AthleteModelPass.family(sport: "Hiking", kind: .outdoorRecreation), .hiking)
        XCTAssertEqual(AthleteModelPass.family(sport: "Cycling", kind: .endurance), .cycling)
        XCTAssertEqual(AthleteModelPass.family(sport: "Strength Training", kind: .strength), .strength)
        XCTAssertEqual(AthleteModelPass.family(sport: "HIIT", kind: .conditioning), .hiit)
        XCTAssertEqual(AthleteModelPass.family(sport: "Yoga", kind: .mobilityRecovery), .mobility)
        XCTAssertEqual(AthleteModelPass.family(sport: "Tennis", kind: .other), .other)
    }
}
