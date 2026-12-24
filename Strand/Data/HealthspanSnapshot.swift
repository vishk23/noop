import Foundation
import StrandAnalytics
import StrandCore

// HealthspanSnapshot.swift — fork feature "AgeLess": the one resolver every AgeLess screen reads, shared by the
// Apple app and the Android core (parity plan 2.3). It reads the stored window and 30-day inputs and runs every
// week through the engine, so no two readers can disagree.

/// The stored AgeLess series a host reads: Apple's `Repository`, the core's store reader on Android.
protocol HealthspanSeriesReading {
    /// The daily values of one computed series, oldest first; `days` nil for the whole history.
    func healthspanSeries(key: String, days: Int?) async -> [(day: String, value: Double)]
    /// Several series at once, each exactly what `healthspanSeries(key:days:)` gives for it. Both hosts answer
    /// with one store read (`StoreReader.exploreSeries(keys:…)`); the default reads key by key.
    func healthspanSeries(keys: [String], days: Int?) async -> [String: [(day: String, value: Double)]]
}

extension HealthspanSeriesReading {
    func healthspanSeries(keys: [String], days: Int?) async -> [String: [(day: String, value: Double)]] {
        var out: [String: [(day: String, value: Double)]] = [:]
        for key in keys { out[key] = await healthspanSeries(key: key, days: days) }
        return out
    }
}

/// One week as the screens show it.
struct HealthspanWeek {
    let day: String
    let inputs: HealthspanEngine.Inputs
    let recentInputs: HealthspanEngine.Inputs?
    let result: HealthspanEngine.Result
    let pace: Double?
    let coveredDays: Int
    /// Where the week's VO₂max came from; nil without one.
    let vo2Source: HealthspanVO2.Source?
    /// What each input stands on (`HealthspanBasis.counts`; VO₂max: its readings). Empty for a week stored
    /// before AI-23 rebuilt it.
    var counts: [HealthspanEngine.Component: Int] = [:]
    /// The newest VO₂max reading behind the week, or the day an entered value was measured.
    var vo2Day: String? = nil
    /// The body-fat reading behind the week's lean mass.
    var bodyFatDay: String? = nil
    /// The least VO₂max the week's long walks and runs allow (`HealthspanVO2.enduranceFloor`); a plausibility
    /// bound, never the measure's value.
    var vo2Floor: Double? = nil

    var isProvisional: Bool { coveredDays < HealthspanWindow.ageWindowDays }

    /// What one measure stands on. The current week's window ends today, an earlier one on its Friday.
    func basis(_ c: HealthspanEngine.Component, today: String) -> HealthspanBasis.Line? {
        HealthspanBasis.line(c, count: counts[c], coveredDays: coveredDays, vo2Source: vo2Source,
                             latestDay: c == .vo2max ? vo2Day : c == .leanMass ? bodyFatDay : nil,
                             weekEnd: min(HealthspanWindow.dayKey(day, plus: 6), today))
    }
    /// The last 30 days run through the engine, for each measure's trend.
    var recentResult: HealthspanEngine.Result? { recentInputs.flatMap(HealthspanEngine.compute) }
    var levers: [HealthspanEngine.Lever] { HealthspanEngine.levers(inputs) }
}

/// Every stored week, oldest first, resolved once.
struct HealthspanSnapshot {
    let weeks: [HealthspanWeek]
    /// The day the snapshot was read, the one clock its notes are judged by.
    var today: String = StoreReader.localDayKey(Date())
    var latest: HealthspanWeek { weeks[weeks.count - 1] }

    /// A stored week's values as engine inputs: the one builder every reader of an AgeLess week uses. Nil when the
    /// week holds none.
    static func weekInputs(_ series: [HealthspanEngine.Component: [String: Double]], day: String, age: Double,
                           sex: HealthspanEngine.Sex) -> HealthspanEngine.Inputs? {
        var x = HealthspanEngine.Inputs(age: age, sex: sex)
        var any = false
        for c in HealthspanEngine.Component.allCases {
            let v = series[c]?[day]
            x.set(c, v)
            any = any || v != nil
        }
        return any ? x : nil
    }

    /// Every series a stored week is built from, 34 in all: the age (whose days name the weeks), the window and
    /// 30-day inputs, what each input stands on, the pace, the covered days and the VO₂max and body-fat notes.
    static var weekKeys: [String] {
        let c = HealthspanEngine.Component.allCases
        return [DailyAnalysis.healthspanAgeKey]
            + c.map(DailyAnalysis.healthspanInputKey) + c.map(DailyAnalysis.healthspanRecentInputKey)
            + [DailyAnalysis.healthspanPaceKey, DailyAnalysis.healthspanCoveredDaysKey,
               DailyAnalysis.healthspanVO2SourceKey, DailyAnalysis.healthspanVO2DayKey,
               DailyAnalysis.healthspanBodyFatDayKey, DailyAnalysis.healthspanVO2FloorKey]
            + c.map(DailyAnalysis.healthspanCountKey)
    }

    /// The stored week series by key and day, read once; `week(day:…)` is the one builder of a `HealthspanWeek`,
    /// so the newest-week read and the full read cannot build a week differently.
    private struct StoredWeeks {
        let days: [String]
        let window: [HealthspanEngine.Component: [String: Double]]
        let recent: [HealthspanEngine.Component: [String: Double]]
        let counts: [HealthspanEngine.Component: [String: Double]]
        let values: [String: [String: Double]]

        init(_ series: [String: [(day: String, value: Double)]]) {
            var values: [String: [String: Double]] = [:]
            for (key, points) in series {
                values[key] = Dictionary(points.map { ($0.day, $0.value) }, uniquingKeysWith: { _, b in b })
            }
            func byComponent(_ key: (HealthspanEngine.Component) -> String) -> [HealthspanEngine.Component: [String: Double]] {
                Dictionary(uniqueKeysWithValues: HealthspanEngine.Component.allCases.map { ($0, values[key($0)] ?? [:]) })
            }
            days = (series[DailyAnalysis.healthspanAgeKey] ?? []).map(\.day)
            window = byComponent(DailyAnalysis.healthspanInputKey)
            recent = byComponent(DailyAnalysis.healthspanRecentInputKey)
            counts = byComponent(DailyAnalysis.healthspanCountKey)
            self.values = values
        }

        func week(day: String, age: Double, sex: HealthspanEngine.Sex) -> HealthspanWeek? {
            guard let x = HealthspanSnapshot.weekInputs(window, day: day, age: age, sex: sex),
                  let result = HealthspanEngine.compute(x) else { return nil }
            func value(_ key: String) -> Double? { values[key]?[day] }
            return HealthspanWeek(day: day, inputs: x,
                                  recentInputs: HealthspanSnapshot.weekInputs(recent, day: day, age: age, sex: sex),
                                  result: result, pace: value(DailyAnalysis.healthspanPaceKey),
                                  coveredDays: Int(value(DailyAnalysis.healthspanCoveredDaysKey) ?? 0),
                                  vo2Source: value(DailyAnalysis.healthspanVO2SourceKey)
                                      .flatMap { HealthspanVO2.Source(rawValue: Int($0)) },
                                  counts: counts.compactMapValues { $0[day].map { Int($0) } },
                                  vo2Day: value(DailyAnalysis.healthspanVO2DayKey).flatMap { HealthspanBasis.dayKey(number: $0) },
                                  bodyFatDay: value(DailyAnalysis.healthspanBodyFatDayKey)
                                      .flatMap { HealthspanBasis.dayKey(number: $0) },
                                  vo2Floor: value(DailyAnalysis.healthspanVO2FloorKey))
        }
    }

    /// The newest week only, for a surface that shows one (the Health tab's tile, the Today widget), without
    /// reading or pricing every stored week: the newest stored day, then that week's values in one read. Should
    /// that week not price, the full snapshot decides, so this is always `load(…)?.weeks.last`.
    @MainActor
    static func latestWeek(repo: any HealthspanSeriesReading, age: Double, sex: HealthspanEngine.Sex) async -> HealthspanWeek? {
        guard let newest = await repo.healthspanSeries(key: DailyAnalysis.healthspanAgeKey, days: nil)
            .map(\.day).max() else { return nil }
        let daysBack = HealthspanSnapshot.date(newest).map { Int(Date().timeIntervalSince($0) / 86_400) } ?? 0
        let stored = StoredWeeks(await repo.healthspanSeries(keys: weekKeys, days: daysBack + 7))
        if let week = stored.week(day: newest, age: age, sex: sex) { return week }
        return await load(repo: repo, age: age, sex: sex)?.weeks.last
    }

    /// The newest week's window inputs only, for a surface that prices one value against it (a goal's AgeLess
    /// line): `latestWeek`'s inputs, so it names the week the AgeLess screens show as the newest.
    @MainActor
    static func latestInputs(repo: any HealthspanSeriesReading, age: Double, sex: HealthspanEngine.Sex) async -> HealthspanEngine.Inputs? {
        await latestWeek(repo: repo, age: age, sex: sex)?.inputs
    }

    /// Every stored week, oldest first, from one grouped read of the 34 week series.
    @MainActor
    static func load(repo: any HealthspanSeriesReading, age: Double, sex: HealthspanEngine.Sex) async -> HealthspanSnapshot? {
        let stored = StoredWeeks(await repo.healthspanSeries(keys: weekKeys, days: nil))
        let weeks = stored.days.compactMap { stored.week(day: $0, age: age, sex: sex) }
        return weeks.isEmpty ? nil : HealthspanSnapshot(weeks: weeks)
    }

    /// Why there is no week to show: what the last pass stored for its current week (AI-29). Nil when no pass
    /// stored one in the last two weeks, so a stale gap never speaks for today.
    @MainActor
    static func gap(repo: any HealthspanSeriesReading) async -> HealthspanWindow.Gap? {
                guard let nights = await repo.healthspanSeries(key: DailyAnalysis.healthspanGapNightsKey, days: 14).max(by: { $0.day < $1.day }) else { return nil }
        let mask = await repo.healthspanSeries(key: DailyAnalysis.healthspanGapMissingKey, days: 14)
            .first { $0.day == nights.day }?.value ?? 0
        return HealthspanWindow.Gap(nights: Int(nights.value), missingMask: mask)
    }
}


extension HealthspanSnapshot {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    /// A stored day key as a local date.
    static func date(_ day: String) -> Date? { dayFormatter.date(from: day) }
}
