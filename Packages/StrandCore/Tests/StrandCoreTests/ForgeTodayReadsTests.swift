import XCTest
import StrandCore
import WhoopStore

/// The Forge Today page reads each kind once and cuts its narrower windows from that read. Every cut must equal what
/// the separate, narrower read returned before: the same rows, in the same order, at midnight and across time zones.
final class ForgeTodayReadsTests: XCTestCase {

    private func workout(_ start: Int, sport: String = "running", strain: Double? = 10) -> WorkoutRow {
        WorkoutRow(startTs: start, endTs: start + 1_800, sport: sport, source: "manual", durationS: 1_800,
                   energyKcal: nil, avgHr: nil, maxHr: nil, strain: strain, distanceM: nil, zonesJSON: nil,
                   notes: nil, steps: nil)
    }

    private func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }

    private func instant(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    // MARK: Workouts

    /// A 3-day read and a 120-day read of the same store at the same moment: the cut of the long one is the short one.
    func testWorkoutCutEqualsTheNarrowStoreRead() async throws {
        let store = try await WhoopStore.inMemory()
        let now = Date(timeIntervalSince1970: 1_765_000_000.75)
        let nowS = Int(now.timeIntervalSince1970)
        let lo = nowS - 3 * 86_400, hi = nowS + 86_400
        let starts = [nowS - 100 * 86_400, lo - 1, lo, lo + 1, nowS - 3_600, nowS, hi, hi + 1]
        _ = try await store.upsertWorkouts(starts.map { workout($0) }, deviceId: "strap")
        let narrow = try await store.workouts(deviceId: "strap", from: lo, to: hi, limit: 10_000)
        let wide = try await store.workouts(deviceId: "strap", from: nowS - 120 * 86_400, to: hi, limit: 10_000)
        XCTAssertEqual(wide.count, 7)
        XCTAssertEqual(ForgeTodayReads.workouts(wide, lastDays: 3, now: now), narrow)
        XCTAssertEqual(narrow.map(\.startTs), [lo, lo + 1, nowS - 3_600, nowS, hi])
    }

    /// The read truncates the clock to whole seconds before it subtracts the days; the cut does the same.
    func testWorkoutCutBoundsAreTheReadsBoundsWithTheClockTruncated() {
        let now = Date(timeIntervalSince1970: 1_000_000.9)
        let lo = 1_000_000 - 2 * 86_400, hi = 1_000_000 + 86_400
        let rows = [workout(hi + 1), workout(hi), workout(lo), workout(lo - 1)]
        XCTAssertEqual(ForgeTodayReads.workouts(rows, lastDays: 2, now: now).map(\.startTs), [hi, lo])
    }

    func testWorkoutCutOfNothingIsNothing() {
        XCTAssertEqual(ForgeTodayReads.workouts([], lastDays: 3, now: Date()), [])
        XCTAssertEqual(ForgeTodayReads.usualEffort([]), [:])
    }

    // MARK: Usual Effort

    /// The median of a sport's sessions with an Effort, from three sessions on: the rule the page computed itself.
    func testUsualEffortIsTheMedianFromThreeSessions() {
        let rows = [workout(1, sport: "running", strain: 12), workout(2, sport: "running", strain: 8),
                    workout(3, sport: "running", strain: 10),
                    workout(4, sport: "cycling", strain: 4), workout(5, sport: "cycling", strain: 6),
                    workout(6, sport: "cycling", strain: 9), workout(7, sport: "cycling", strain: 1),
                    workout(8, sport: "cycling", strain: nil),
                    workout(9, sport: "rowing", strain: 7), workout(10, sport: "rowing", strain: 7),
                    workout(11, sport: "rowing", strain: nil)]
        XCTAssertEqual(ForgeTodayReads.usualEffort(rows), ["running": 10, "cycling": 5])
    }

    // MARK: Weights

    private func manual(_ day: String, _ kg: Double, at: Int) -> BodyWeightRow {
        BodyWeightRow(id: "w-\(day)-\(at)", deviceId: "noop", day: day, takenAt: at, weightKg: kg, source: "manual")
    }

    /// The day keys of the read: from the key of `now − days` to the key of `now + 1 day`, in the given zone. The
    /// same instant shortly after midnight in Berlin (the night clocks go forward) is the afternoon before in Los
    /// Angeles, so the two keep different days.
    func testWeightCutFollowsTheTimeZonesDayKeys() {
        let now = instant("2026-03-28T23:30:00Z")
        let entries = ["2026-03-31", "2026-03-30", "2026-03-29", "2026-03-26", "2026-03-25"].map {
            WeightEntry(id: $0, day: $0, value: 80, source: .appleHealth, takenAt: nil, note: nil)
        }
        XCTAssertEqual(ForgeTodayReads.weights(entries, lastDays: 3, now: now, timeZone: zone("Europe/Berlin")).map(\.day),
                       ["2026-03-30", "2026-03-29", "2026-03-26"])
        XCTAssertEqual(ForgeTodayReads.weights(entries, lastDays: 3, now: now,
                                               timeZone: zone("America/Los_Angeles")).map(\.day),
                       ["2026-03-29", "2026-03-26", "2026-03-25"])
    }

    /// At local midnight the day three days back is in, the one before it is out.
    func testWeightCutAtMidnight() {
        let now = instant("2026-01-09T23:00:00Z")  // 2026-01-10 00:00 in Berlin
        let entries = ["2026-01-07", "2026-01-06"].map {
            WeightEntry(id: $0, day: $0, value: 80, source: .appleHealth, takenAt: nil, note: nil)
        }
        XCTAssertEqual(ForgeTodayReads.weights(entries, lastDays: 3, now: now, timeZone: zone("Europe/Berlin")).map(\.day),
                       ["2026-01-07"])
    }

    /// The merge of NOOP weigh-ins over Apple Health days works day by day, so merging the long read and cutting it
    /// equals merging the short read: a NOOP weigh-in still hides Apple's cell of its own day and no other.
    func testWeightCutOfTheMergedLongReadEqualsTheMergedShortRead() async throws {
        let berlin = zone("Europe/Berlin")
        let now = instant("2026-01-09T23:00:00Z")
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = berlin; fmt.dateFormat = "yyyy-MM-dd"
        func read(days: Int, _ store: WhoopStore, apple: [(day: String, value: Double)]) async throws -> [WeightEntry] {
            let from = fmt.string(from: now.addingTimeInterval(-Double(days) * 86_400))
            let to = fmt.string(from: now.addingTimeInterval(86_400))
            let rows = try await store.bodyWeights(deviceId: "noop", from: from, to: to)
            return WeightSeries.mergeEntries(manual: rows, appleHealth: apple.filter { $0.day >= from && $0.day <= to })
        }
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertBodyWeights([manual("2026-01-10", 81, at: 1_768_000_000),
                                               manual("2026-01-07", 82, at: 1_767_740_000),
                                               manual("2026-01-06", 83, at: 1_767_650_000),
                                               manual("2025-12-01", 85, at: 1_764_550_000)])
        let apple: [(day: String, value: Double)] = [("2026-01-10", 79), ("2026-01-08", 80), ("2026-01-05", 84)]
        let narrow = try await read(days: 3, store, apple: apple)
        let wide = try await read(days: 60, store, apple: apple)
        XCTAssertEqual(ForgeTodayReads.weights(wide, lastDays: 3, now: now, timeZone: berlin), narrow)
        XCTAssertEqual(narrow.map(\.day), ["2026-01-10", "2026-01-08", "2026-01-07"])
        XCTAssertEqual(wide.count, 6)
    }

    /// The last weigh-in day out of the one long read equals the old rule: the newest day of the short read, or,
    /// when the short read had none, the newest of the long one.
    func testLastWeighDayEqualsTheTwoReadRule() {
        let now = instant("2026-01-09T23:00:00Z")
        let berlin = zone("Europe/Berlin")
        func entries(_ days: [String]) -> [WeightEntry] {
            days.map { WeightEntry(id: $0, day: $0, value: 80, source: .appleHealth, takenAt: nil, note: nil) }
        }
        for days in [["2026-01-10", "2025-12-20"], ["2025-12-20", "2025-11-30"], ["2026-01-07"], []] {
            let wide = entries(days)
            let narrow = ForgeTodayReads.weights(wide, lastDays: 3, now: now, timeZone: berlin)
            let old = narrow.map(\.day).max() ?? wide.map(\.day).max()
            XCTAssertEqual(ForgeTodayReads.lastWeighDay(wide), old, "\(days)")
        }
    }

    // MARK: ECG

    /// The page kept readings whose end lies at or after `now − days`. The store is asked with the first whole second
    /// that qualifies, so a reading one second earlier is left out and one at the bound is kept.
    func testEcgLowerBoundIsTheFirstWholeSecondThePageKept() {
        let now = Date(timeIntervalSince1970: 2_000_000.25)
        let cutoff = now.addingTimeInterval(-3 * 86_400)
        let bound = ForgeTodayReads.ecgEndLowerBound(lastDays: 3, now: now)
        XCTAssertEqual(bound, 2_000_000 - 3 * 86_400 + 1)
        XCTAssertTrue(Date(timeIntervalSince1970: TimeInterval(bound)) >= cutoff)
        XCTAssertFalse(Date(timeIntervalSince1970: TimeInterval(bound - 1)) >= cutoff)
        let whole = Date(timeIntervalSince1970: 2_000_000)
        XCTAssertEqual(ForgeTodayReads.ecgEndLowerBound(lastDays: 3, now: whole), 2_000_000 - 3 * 86_400)
    }
}
