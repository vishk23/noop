import Foundation
import XCTest
import StrandAnalytics
import StrandCore
import WhoopProtocol
import WhoopStore
@testable import NoopCore

/// Today's daytime stress for Android (parity plan 1.3): the core reads the store's union and scores it exactly as
/// `DaytimeStress.analyze` scores the same samples, the way Apple's `StressDayCurve` does.
@MainActor
final class CoreStressTests: XCTestCase {
    func testTheCoreScoresTodayAsTheAnalyticsDo() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(15 * 3_600)
        let start = Int(calendar.startOfDay(for: now).timeIntervalSince1970) + 8 * 3_600
        // Seven waking hours at one sample a second, as the strap records, the heart rate climbing through the day.
        let hr = (0..<(7 * 3_600)).map { HRSample(ts: start + $0, bpm: 60 + $0 / 1_200) }
        // One beat a second with a little alternation, shortening as the rate climbs, so each hour has an RMSSD.
        let rr = (0..<(7 * 3_600)).map { i in
            RRInterval(ts: start + i, rrMs: 60_000 / (60 + i / 1_200) + (i % 2 == 0 ? 15 : -15))
        }
        try await store.insert(Streams(hr: hr, rr: rr), deviceId: "my-whoop")

        let empty = await CoreStress.fingerprint(reader: reader, now: now.addingTimeInterval(-12 * 3_600))
        let fingerprint = await CoreStress.fingerprint(reader: reader, now: now)
        XCTAssertNotEqual(empty, fingerprint)

        let output = await CoreStress.day(reader: reader, personalBaseline: false, now: now)
        let stored = await reader.rrIntervals(from: start, to: Int(now.timeIntervalSince1970), limit: 200_000)
        let expected = DaytimeStress.analyze(hr: hr, rr: stored, gravity: [],
                                             tzOffsetSeconds: TimeZone.current.secondsFromGMT(for: now),
                                             mode: .dayRelative, includeTimeline: true)
        XCTAssertFalse(output.usesPersonalBaseline)
        XCTAssertEqual(output.hours.map(\.level), expected.hours.map(\.level))
        XCTAssertEqual(output.timeline.count, expected.timeline.count)
        XCTAssertEqual(output.dayMean, expected.dayMean)
        XCTAssertEqual(output.highStressMinutes, expected.highStressMinutes)
        XCTAssertFalse(output.hours.compactMap(\.level).isEmpty)

        // The answer Kotlin parses (`CoreStressTest`), pinned by shape; NOOP_UPDATE_TRAINING_FIXTURES=1 rewrites it.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("android/app/src/test/resources/stress/day.json")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(output)
        if ProcessInfo.processInfo.environment["NOOP_UPDATE_TRAINING_FIXTURES"] == "1" {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        let pinned = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(pinned.keys), Set(fresh.keys))
    }

    func testTooLittleHeartRateIsAnEmptyDay() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let output = await CoreStress.day(reader: reader, personalBaseline: true)
        XCTAssertTrue(output.hours.isEmpty)
        XCTAssertNil(output.dayMean)
        XCTAssertFalse(output.usesPersonalBaseline)
    }

    // MARK: - The daily score (`stress.daily`)

    /// Thirty coupled nights and a stressed day, as Android hands them over (`CoreStress.daily`).
    private func dailyArgs(hrvEpoch: Double = 0, recoveryEpoch: Double = 0) -> (args: [String: Any], days: [DailyMetric]) {
        var days: [DailyMetric] = (1...30).map { i in
            let wobble = Double((i * 7) % 11) - 5
            return DailyMetric(day: String(format: "2026-03-%02d", i), totalSleepMin: nil, efficiency: nil, deepMin: nil,
                               remMin: nil, lightMin: nil, disturbances: nil, restingHr: 50 + Int(wobble),
                               avgHrv: 70 - wobble * 2 + Double(i % 2), recovery: nil, strain: nil, exerciseCount: nil)
        }
        days.append(DailyMetric(day: "2026-04-01", totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                                lightMin: nil, disturbances: nil, restingHr: 58, avgHrv: 55, recovery: nil, strain: nil,
                                exerciseCount: nil))
        days.append(DailyMetric(day: "2026-04-02", totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                                lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: nil, strain: nil,
                                exerciseCount: nil))
        let wire: [[String: Any]] = days.map { d in
            var o: [String: Any] = ["day": d.day]
            if let r = d.restingHr { o["restingHr"] = r }
            if let h = d.avgHrv { o["avgHrv"] = h }
            return o
        }
        return (["days": wire, "stored": ["2026-03-04": 2.5], "hrvBaselineEpoch": hrvEpoch,
                 "recoveryBaselineEpoch": recoveryEpoch], days)
    }

    private func dailyCall(_ args: [String: Any]) async throws -> String {
        await CoreCall.run("stress.daily", String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self))
    }

    func testTheDailyScoreIsTheCoresOneFormulaWithTheRecalibrationCut() async throws {
        // A reset on 2026-03-19 12:00 UTC: the first night counted is 2026-03-20.
        let epoch = 1_773_921_600.0
        let (args, days) = dailyArgs(hrvEpoch: epoch, recoveryEpoch: epoch)
        let raw = try await dailyCall(args)
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        let cut = StressMath.Cut(hrvBaselineEpoch: epoch, recoveryBaselineEpoch: epoch)
        XCTAssertNotNil(cut.hrvFirstNight)
        let expected = try XCTUnwrap(StressMath.daily(days: days, stored: ["2026-03-04": 2.5], cut: cut))
        XCTAssertEqual(answer["day"] as? String, "2026-04-01")
        XCTAssertEqual(try XCTUnwrap(answer["score"] as? Double), expected.score, accuracy: 1e-12)
        XCTAssertEqual(answer["usingStored"] as? Bool, false)
        XCTAssertEqual(try XCTUnwrap(answer["rhrDelta"] as? Double), try XCTUnwrap(expected.rhrDelta), accuracy: 1e-12)
        let trend = try XCTUnwrap(answer["trend"] as? [[String: Any]])
        XCTAssertEqual(trend.map { $0["day"] as? String }, expected.trend.map(\.day))
        XCTAssertEqual(trend.first { $0["day"] as? String == "2026-03-04" }?["value"] as? Double, 2.5)
        let uncut = try XCTUnwrap(StressMath.daily(days: days, stored: ["2026-03-04": 2.5], cut: .none))
        XCTAssertNotEqual(uncut.score, expected.score, accuracy: 1e-6)
    }

    func testNoSignalIsNull() async throws {
        let answer = try await dailyCall(["days": [["day": "2026-07-01"]], "stored": [String: Double]()])
        XCTAssertEqual(answer, "null")
    }

    /// The answer Kotlin parses (`StressModelTest`); NOOP_UPDATE_TRAINING_FIXTURES=1 rewrites it.
    func testTheDailyAnswerKotlinParsesIsPinned() async throws {
        let answer = try await dailyCall(dailyArgs().args)
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("android/app/src/test/resources/stress/daily.json")
        if ProcessInfo.processInfo.environment["NOOP_UPDATE_TRAINING_FIXTURES"] == "1" {
            try Data(answer.utf8).write(to: file)
        }
        let pinned = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
        let fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(answer.utf8)) as? NSDictionary)
        XCTAssertEqual(pinned, fresh)
    }
}
