import GRDB
import XCTest
@testable import NoopCore
import StrandCore
import WhoopProtocol
import WhoopStore

/// The whole path the Android battery fix touches, on three weeks of made-up strap data: Android's own statements go
/// through `CoreSql`, the post-offload pass runs, and what it stored must be exactly what a full recalculation of
/// the same data stores. Keeping a day is only allowed when recalculating it would change nothing.
@MainActor
final class HostWriteReuseTests: XCTestCase {
    private let profile = CoreAnalysis.Profile(age: 40, sex: "male", weightKg: 80, heightCm: 180, hrMaxOverride: 0)
    private let strap = "my-whoop"
    private let window = 21

    private func midnight(_ daysAgo: Int) -> Int {
        Int(Calendar.current.startOfDay(for: Date().addingTimeInterval(-Double(daysAgo) * 86_400)).timeIntervalSince1970)
    }

    /// A night from 23:00 to 07:00 and a day with one hour of effort, a value every twenty seconds, different each day.
    private func streams(_ daysAgo: Int) -> Streams {
        let start = midnight(daysAgo) - 3_600
        let end = min(midnight(daysAgo) + 23 * 3_600, Int(Date().timeIntervalSince1970) - 60)
        var out = Streams()
        for ts in stride(from: start, to: end, by: 20) {
            let hour = Double(ts - midnight(daysAgo)) / 3_600
            let asleep = hour < 7
            let effort = hour >= 17 && hour < 18
            let wave = Int(4 * sin(Double(ts) / 900)) + daysAgo % 5
            let bpm = (asleep ? 52 : effort ? 145 : 75) + wave
            out.hr.append(HRSample(ts: ts, bpm: bpm))
            out.rr.append(RRInterval(ts: ts, rrMs: 60_000 / bpm + (ts / 20 % 3) * 15))
            let move = asleep ? 0.0 : (effort ? 0.5 : 0.15) * sin(Double(ts))
            out.gravity.append(GravitySample(ts: ts, x: move, y: move / 2, z: 1 - abs(move)))
            out.skinTemp.append(SkinTempSample(ts: ts, raw: 3_300 + wave))
        }
        return out
    }

    private func pass(_ store: WhoopStore, afterOffload: Bool) async -> [String] {
        var settings = CoreAnalysis.Settings.standard
        settings.afterOffload = afterOffload
        _ = CoreAnalysis.PassLog.drain()
        _ = await CoreAnalysis.run(store: store, deviceId: strap, profile: profile, settings: settings, days: window)
        return CoreAnalysis.PassLog.drain()
    }

    private func reused(_ lines: [String]) throws -> Int {
        let line = try XCTUnwrap(lines.first { $0.hasPrefix("re-score: scanned ") }, "\(lines.suffix(5))")
        return try XCTUnwrap(Int(line.components(separatedBy: "reused ").last?.prefix { $0.isNumber } ?? ""))
    }

    /// Every scored value the pass stores: daily rows, derived series, nights and detected workouts.
    private func results(_ store: WhoopStore) async throws -> [String] {
        try await store.registryWriter.read { db in
            try ["dailyMetric", "metricSeries", "sleepSession", "workout"].flatMap { table in
                try Row.fetchAll(db, sql: "SELECT * FROM \(table) WHERE deviceId LIKE '%-noop'")
                    .map { "\(table) \($0)" }.sorted()
            }
        }
    }

    private func sql(_ store: WhoopStore, _ statements: [(String, [Any])]) async throws {
        let answer = await CoreSql.exec(["statements": statements.map { ["sql": $0.0, "args": $0.1] }], in: store.registryWriter)
        XCTAssertFalse(answer.contains("error"), answer)
    }

    private func seeded() async throws -> WhoopStore {
        CoreAnalysis.forgetProcessBookkeepingForTesting()
        let store = try await WhoopStore.inMemory()
        try await store.upsertDevice(id: strap, mac: nil, name: "WHOOP")
        try await sql(store, [("INSERT OR REPLACE INTO `pairedDevice` (`id`, `brand`, `model`, `sourceKind`, `capabilities`, "
            + "`status`, `addedAt`, `lastSeenAt`) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [strap, "WHOOP", "5.0", "liveBLE", "hr", "active", 0, 0])])
        for day in 0..<window { try await store.insert(streams(day), deviceId: strap) }
        try await settle(store)
        return store
    }

    /// Full passes until one changes nothing: each scores with the baselines and habits the one before learned.
    private func settle(_ store: WhoopStore) async throws {
        var last: [String] = []
        for _ in 0..<8 {
            _ = await pass(store, afterOffload: false)
            let now = try await results(store)
            if now == last { return }
            last = now
        }
        XCTFail("the full pass never settles on the made-up data")
    }

    private func copy(_ store: WhoopStore) async throws -> WhoopStore {
        let other = try await WhoopStore.inMemory()
        try store.registryWriter.backup(to: other.registryWriter)
        return other
    }

    /// The post-offload pass and a full recalculation, each from the same starting point, must store the same.
    private func check(_ store: WhoopStore, _ name: String, reusing expected: ClosedRange<Int>,
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        let recalculated = try await copy(store)
        let kept = try reused(await pass(store, afterOffload: true))
        XCTAssertTrue(expected.contains(kept), "\(name): kept \(kept) days", file: file, line: line)
        _ = await pass(recalculated, afterOffload: false)
        let quick = Set(try await results(store)), full = Set(try await results(recalculated))
        let onlyQuick = quick.subtracting(full).sorted(), onlyFull = full.subtracting(quick).sorted()
        XCTAssertTrue(onlyQuick.isEmpty && onlyFull.isEmpty,
                      "\(name): quick \(onlyQuick.prefix(2)) full \(onlyFull.prefix(2))", file: file, line: line)
        try await settle(store)
    }

    private func liveHeartRate(_ ts: Int, bpm: Int = 88) -> (String, [Any]) {
        ("INSERT OR IGNORE INTO `hrSample` (`deviceId`, `ts`, `bpm`, `synced`) VALUES (?, ?, ?, ?)", [strap, ts, bpm, 0])
    }

    func testEveryKindOfAndroidWriteGivesWhatAFullRecalculationGives() async throws {
        let store = try await seeded()
        let seed = try await results(store)
        XCTAssertTrue(seed.contains { $0.hasPrefix("sleepSession") }, "the made-up nights are found")
        XCTAssertGreaterThan(seed.filter { $0.hasPrefix("dailyMetric") }.count, 15)
        let now = Int(Date().timeIntervalSince1970)

        // The minute-by-minute life of a phone in a pocket: live pulse, battery, "seen".
        try await sql(store, (0..<30).map { liveHeartRate(now - 59 + $0) }
            + [("INSERT OR IGNORE INTO `battery` (`deviceId`, `ts`, `soc`, `mv`, `charging`, `synced`) VALUES (?, ?, ?, ?, ?, ?)",
                [strap, now, 80, 3_900, 0, 0]),
               ("UPDATE pairedDevice SET lastSeenAt = ? WHERE id = ? AND status != 'archived'", [now, strap])])
        try await check(store, "live pulse", reusing: 18...19)

        // History that arrives late for an old day.
        try await sql(store, (0..<600).map { liveHeartRate(midnight(10) + 12 * 3_600 + $0 * 10 + 5, bpm: 150) })
        try await check(store, "late samples on day 10", reusing: 1...20)

        // A workout the wearer enters on an old day.
        try await sql(store, [("INSERT INTO `workout` (`deviceId`, `startTs`, `endTs`, `sport`, `source`, `durationS`) "
            + "VALUES (?, ?, ?, ?, ?, ?)", [strap, midnight(6) + 13 * 3_600, midnight(6) + 14 * 3_600, "Running", "manual", 3_600])])
        try await check(store, "workout on day 6", reusing: 1...21)

        // A Health Connect import: steps, weight and a workout.
        let day = StoreReader.localDayKey(Date().addingTimeInterval(-3 * 86_400))
        _ = try await HealthConnectRows.store([
            "appleDaily": [["deviceId": "health-connect".databaseValue, "day": day.databaseValue,
                            "steps": 9_000.databaseValue, "weightKg": 84.5.databaseValue]],
            "workout": [["deviceId": "health-connect".databaseValue, "startTs": (midnight(3) + 10 * 3_600).databaseValue,
                         "endTs": (midnight(3) + 11 * 3_600).databaseValue, "sport": "Cycling".databaseValue,
                         "source": "health-connect".databaseValue, "durationS": 3_600.databaseValue]],
        ], in: store.registryWriter)
        try await check(store, "Health Connect import", reusing: 1...21)

        // An imported night.
        try await sql(store, [("INSERT INTO `sleepSession` (`deviceId`, `startTs`, `endTs`, `userEdited`) VALUES (?, ?, ?, ?)",
                               ["health-connect", midnight(4) + 3_600, midnight(4) + 5 * 3_600, 0])])
        try await check(store, "imported night", reusing: 1...21)

        // A night the wearer corrects.
        try await sql(store, [("UPDATE sleepSession SET userEdited = 1, endTs = endTs - 3600 WHERE deviceId = ? AND startTs = "
            + "(SELECT MAX(startTs) FROM sleepSession WHERE deviceId = ? AND startTs < ?)",
            [strap + "-noop", strap + "-noop", midnight(5)])])
        try await check(store, "corrected night", reusing: 0...20)

        // Samples deleted from an old afternoon.
        try await sql(store, [("DELETE FROM hrSample WHERE deviceId = ? AND ts >= ? AND ts <= ?",
                               [strap, midnight(8) + 17 * 3_600, midnight(8) + 18 * 3_600])])
        try await check(store, "deleted samples", reusing: 0...20)

        // A clean-up that names no days recalculates everything, as before.
        try await sql(store, [("DELETE FROM hrSample WHERE ts < ? OR ts > ?", [midnight(15), now + 86_400])])
        try await check(store, "clean-up", reusing: 0...0)
    }
}
