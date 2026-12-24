import Foundation
import WhoopStore

// The phone's health store is Apple Health on iOS and Health Connect on Android, filed under two namespaces
// (`apple-health`, `health-connect`). A read that names one of them answers nothing on the other platform: phone
// steps, active energy and VO₂max reads that named only `apple-health` were empty on every Android install. These
// are the reads such a caller goes through instead, so the two namespaces are named in one place.

/// Phone health data read from both namespaces a phone can carry it in, merged by one rule.
public enum PhoneHealthReads {
    /// Every namespace a phone's health store is filed under, Apple Health first.
    public static let sources = [MetricResolver.appleHealthSource, MetricResolver.healthConnectSource]

    /// The phone's daily rows over `[from, to]` from both namespaces, one row per day (`merged`).
    public static func daily(store: WhoopStore, from: String, to: String) async throws -> [AppleDaily] {
        var perSource: [[AppleDaily]] = []
        for source in sources {
            perSource.append(try await store.appleDaily(deviceId: source, from: from, to: to))
        }
        return merged(perSource)
    }

    /// One row per day out of the per-source lists, ascending by day. Counts (steps, active and basal energy) take
    /// the LARGER value, since two stores writing the same day are the same activity twice (#589); every other field
    /// takes the first source that has it. A single source passes through with only the ordering applied, so an
    /// Apple-only install reads what it read before.
    public static func merged(_ perSource: [[AppleDaily]]) -> [AppleDaily] {
        var byDay: [String: AppleDaily] = [:]
        for rows in perSource {
            for row in rows {
                guard let earlier = byDay[row.day] else { byDay[row.day] = row; continue }
                byDay[row.day] = AppleDaily(
                    day: row.day,
                    steps: larger(earlier.steps, row.steps),
                    activeKcal: larger(earlier.activeKcal, row.activeKcal),
                    basalKcal: larger(earlier.basalKcal, row.basalKcal),
                    vo2max: earlier.vo2max ?? row.vo2max,
                    avgHr: earlier.avgHr ?? row.avgHr,
                    maxHr: earlier.maxHr ?? row.maxHr,
                    walkingHr: earlier.walkingHr ?? row.walkingHr,
                    weightKg: earlier.weightKg ?? row.weightKg)
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    /// The phone's hourly steps over `[fromTs, toTs]` from both namespaces, keyed by the hour's start (`mergedHours`).
    public static func stepHours(store: WhoopStore, fromTs: Int, toTs: Int) async throws -> [(ts: Int, steps: Int)] {
        var perSource: [[(ts: Int, steps: Int)]] = []
        for source in sources {
            perSource.append(try await store.appleStepHours(deviceId: source, fromTs: fromTs, toTs: toTs))
        }
        return mergedHours(perSource)
    }

    /// One count per hour out of the per-source lists, ascending: the LARGER of the two for an hour rather than their
    /// sum, since a phone and a watch writing the same hour are the same steps twice (#589).
    public static func mergedHours(_ perSource: [[(ts: Int, steps: Int)]]) -> [(ts: Int, steps: Int)] {
        var byHour: [Int: Int] = [:]
        for rows in perSource {
            for row in rows { byHour[row.ts] = max(byHour[row.ts] ?? row.steps, row.steps) }
        }
        return byHour.keys.sorted().map { (ts: $0, steps: byHour[$0]!) }
    }

    /// The phone's measured VO₂max over `[from, to]`, one reading per day with the namespace it came from: Apple
    /// Health's where it has one, Health Connect's for the other days.
    public static func vo2max(store: WhoopStore, from: String, to: String) async throws
        -> [(day: String, value: Double, source: String)] {
        var perSource: [(source: String, points: [MetricPoint])] = []
        for source in sources {
            perSource.append((source, try await store.metricSeries(deviceId: source, key: "vo2max", from: from, to: to)))
        }
        return mergedVO2max(perSource)
    }

    /// One reading per day out of the per-source series, ascending by day; the first source with a positive value
    /// for a day wins it.
    public static func mergedVO2max(_ perSource: [(source: String, points: [MetricPoint])])
        -> [(day: String, value: Double, source: String)] {
        var byDay: [String: (value: Double, source: String)] = [:]
        for (source, points) in perSource {
            for point in points where point.value > 0 && byDay[point.day] == nil {
                byDay[point.day] = (point.value, source)
            }
        }
        return byDay.keys.sorted().map { (day: $0, value: byDay[$0]!.value, source: byDay[$0]!.source) }
    }

    private static func larger<T: Comparable>(_ a: T?, _ b: T?) -> T? {
        guard let a else { return b }
        guard let b else { return a }
        return max(a, b)
    }
}
