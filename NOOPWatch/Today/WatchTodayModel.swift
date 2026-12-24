import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - The Today page's reading of the phone's state
//
// Every Today readout (the rings, the tiles and the detail pages) resolves its value here, from the same
// link state and the same clock, so a tile and the page it opens cannot disagree. Nothing here computes a
// score: the values are the phone's, and a calibrating, missing or aged-out score resolves to nil, which
// every view draws as an empty track and a dash.

/// A page the Today tiles and rings open.
enum TodayDetail: String, Hashable, CaseIterable {
    case charge, effort, rest, stress, heartRate, water, caffeine, momentum, goals, nextSession, energy, cycle,
         strap, vitals, weight, trend
}

/// One of the three scores, as the Today page draws it.
struct TodayScore: Identifiable {
    enum Kind: String { case charge, effort, rest }

    let kind: Kind
    /// The phone's value, kept even when it may not be shown (see `numberText`).
    let value: Double?
    /// The phone marked the score as calibrating.
    let calibrating: Bool
    /// The whole snapshot has aged out.
    let stale: Bool
    /// The figure the phone prints for it (Effort on the 0 to 21 axis), when not the rounded value.
    let shown: String?

    var id: String { kind.rawValue }

    var detail: TodayDetail {
        switch kind {
        case .charge: return .charge
        case .effort: return .effort
        case .rest: return .rest
        }
    }

    var label: String {
        switch kind {
        case .charge: return DomainTheme.charge.productName
        case .effort: return DomainTheme.effort.productName
        case .rest: return DomainTheme.rest.productName
        }
    }

    var symbol: String {
        switch kind {
        case .charge: return "bolt.heart.fill"
        case .effort: return "flame.fill"
        case .rest: return "bed.double.fill"
        }
    }

    /// The value that may be shown: nil while calibrating, missing or stale.
    var shownValue: Double? {
        guard let value, !calibrating, !stale else { return nil }
        return value
    }

    /// The printed number, or nil when there is none the watch may show.
    var numberText: String? {
        guard let v = shownValue else { return nil }
        return shown ?? "\(Int(v.rounded()))"
    }

    /// The ring fill, or nil (an empty track) when there is no number to show.
    var fraction: Double? { shownValue.map { min(max($0 / 100, 0), 1) } }

    var color: Color {
        switch kind {
        case .charge: return shownValue.map { ForgeWatchPalette.charge($0) } ?? ForgeWatchPalette.charge
        case .effort: return ForgeWatchPalette.effort
        case .rest: return ForgeWatchPalette.rest
        }
    }

    /// What stands in for the number: "Needs more data" while calibrating, the age when stale.
    func placeholder(snapshot: WatchScoreSnapshot?, now: Date) -> String {
        if stale, let snapshot { return String(localized: "stale · \(snapshot.freshnessText(now: now))") }
        if calibrating { return String(localized: "Needs more data") }
        return "–"
    }
}

/// The link state read once for one drawing of a Today view, with the one clock it is judged against.
struct TodayContext {
    let bundle: WatchStateBundle?
    let snapshot: WatchScoreSnapshot?
    let fitness: FitnessWidgetSnapshot?
    let goals: GoalWidgetSnapshot?
    let hydrationMl: Double
    let caffeineMg: Double
    /// The watch's local day (yyyy-MM-dd).
    let today: String
    let now: Date

    init(link: WatchLink, now: Date = Date()) {
        bundle = link.bundle
        snapshot = link.snapshot
        fitness = link.fitness
        goals = link.goals
        hydrationMl = link.hydrationMl
        caffeineMg = link.caffeineMg
        today = WatchWrite.dayKey(for: now)
        self.now = now
    }

    /// Nothing has ever synced: the page shows the "open NOOP on your iPhone" state.
    var hasNothing: Bool { bundle == nil && snapshot == nil }

    /// The scores have aged out (or there are none), so every score shows a dash.
    var stale: Bool { snapshot?.isStale(now: now) ?? true }

    /// The bundle describes the watch's current day; day-scoped values (traces, energy) need it.
    var bundleIsToday: Bool { bundle?.day == today }

    // MARK: Scores

    func score(_ kind: TodayScore.Kind) -> TodayScore {
        let s = snapshot
        switch kind {
        case .charge:
            return TodayScore(kind: .charge, value: s?.charge, calibrating: s?.chargeCalibrating ?? false,
                              stale: stale, shown: nil)
        case .effort:
            return TodayScore(kind: .effort, value: s?.effort, calibrating: s?.effortCalibrating ?? false,
                              stale: stale, shown: s?.effortShown)
        case .rest:
            return TodayScore(kind: .rest, value: s?.rest, calibrating: s?.restCalibrating ?? false,
                              stale: stale, shown: nil)
        }
    }

    var scores: [TodayScore] { [score(.charge), score(.effort), score(.rest)] }

    // MARK: Day values

    /// Last night, when the scores are current (an aged-out night is not shown as last night).
    var sleep: FitnessWidgetSnapshot.Sleep? { stale ? nil : fitness?.sleep }

    var stressTrace: WatchStateBundle.Trace? {
        guard bundleIsToday, let t = bundle?.stressTrace, t.lastValue != nil else { return nil }
        return t
    }

    /// The latest scored stress level of today, the one figure the tile and the detail both print.
    var stressNow: Double? { stressTrace?.lastValue }

    var hrTrace: WatchStateBundle.Trace? {
        guard bundleIsToday, let t = bundle?.hrTrace, t.lastValue != nil else { return nil }
        return t
    }

    /// Today's heart-rate range from the phone's trace (lowest and highest point drawn).
    var hrRange: (low: Int, high: Int)? {
        let values = hrTrace?.values.compactMap { $0 } ?? []
        guard let lo = values.min(), let hi = values.max() else { return nil }
        return (Int(lo.rounded()), Int(hi.rounded()))
    }

    var hydrationGoalMl: Double? { bundle?.hydration?.goalMl }
    var hydrationPresetsMl: [Double] {
        let presets = bundle?.hydration?.presetsMl ?? []
        return presets.isEmpty ? [250, 500] : presets
    }
    var showsWater: Bool { bundle?.hydration != nil || hydrationMl > 0 }

    var caffeine: WatchStateBundle.Caffeine? { bundle?.caffeine.flatMap { $0.day == today ? $0 : nil } }
    var showsCaffeine: Bool { bundle?.caffeine != nil || caffeineMg > 0 }

    var momentum: WatchStateBundle.Momentum? { bundle?.momentum }
    var energy: WatchStateBundle.Energy? { bundleIsToday ? bundle?.energy : nil }
    var cycle: WatchStateBundle.Cycle? { bundle?.cycle }
    var strap: WatchStateBundle.Strap? { bundle?.strap }

    /// The next planned session, unless its time has passed.
    var nextSession: WatchStateBundle.NextSession? {
        guard let s = bundle?.nextSession else { return nil }
        if let at = s.at, at < now.addingTimeInterval(-3600) { return nil }
        return s
    }

    var goalList: [GoalWidgetSnapshot.Goal] { goals?.goals ?? [] }
    var dailyGoals: [GoalWidgetSnapshot.Daily] { goals?.dailyGoals ?? [] }
    var showsGoals: Bool { !goalList.isEmpty || !dailyGoals.isEmpty }

    var vitals: [FitnessWidgetSnapshot.Vital] { stale ? [] : (fitness?.vitals ?? []) }
    var weight: FitnessWidgetSnapshot.Weight? {
        guard let w = fitness?.weight, w.latest != nil else { return nil }
        return w
    }
    var trend: [WatchStateBundle.TrendDay] { bundle?.trend ?? [] }

    // MARK: HRV and resting heart rate (today's values against the usual range)

    /// Today's entry of a 14-day fitness series. Nil when today has no value yet: an earlier day's
    /// reading is never shown as today's.
    private func todayValue(_ series: [Double?]) -> Double? {
        guard let f = fitness, let i = f.days.lastIndex(of: today), i < series.count else { return nil }
        return series[i]
    }

    var hrv: Double? { todayValue(fitness?.hrv ?? []) }
    var rhr: Double? { todayValue(fitness?.rhr ?? []) }
    var hrvUsual: FitnessWidgetSnapshot.Usual? { fitness?.hrvUsual }
    var rhrUsual: FitnessWidgetSnapshot.Usual? { fitness?.rhrUsual }

    /// The last seven days of Effort, oldest first, with the day letter and the printed figure.
    var effortWeek: [TodayEffortDay] {
        guard let f = fitness else { return [] }
        let n = min(7, f.effort.count, f.dayLetters.count)
        guard n > 0 else { return [] }
        let start = f.effort.count - n
        let letterStart = f.dayLetters.count - n
        return (0..<n).map { i in
            let text: String? = (start + i) < f.effortTexts.count ? f.effortTexts[start + i] : nil
            return TodayEffortDay(id: i, letter: f.dayLetters[letterStart + i], value: f.effort[start + i],
                                  text: text)
        }
    }
}

/// One day of the Effort week: NOOP's 0 to 100 value for the bar, the phone's printed figure.
struct TodayEffortDay: Identifiable {
    let id: Int
    let letter: String
    let value: Double?
    let text: String?
}

// MARK: - Formatting

/// The page's number formats, so every view prints a value the same way.
enum TodayFormat {
    /// "7h 12m", or "45m" below an hour.
    static func duration(minutes: Double) -> String {
        let total = max(0, Int(minutes.rounded()))
        let h = total / 60, m = total % 60
        if h == 0 { return String(localized: "\(m) min") }
        return String(localized: "\(h)h \(m)m")
    }

    /// A whole number with the locale's grouping ("1,250").
    static func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }

    /// A change with its sign and one decimal ("+0.4", "−1.2").
    static func signed(_ value: Double) -> String {
        let text = abs(value).formatted(.number.precision(.fractionLength(1)))
        return value < 0 ? "−\(text)" : "+\(text)"
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// A day key ("2026-12-06") as a short weekday, or the key itself when it does not parse.
    static func weekday(_ dayKey: String) -> String {
        guard let day = Self.date(dayKey: dayKey) else { return dayKey }
        return day.formatted(.dateTime.weekday(.narrow))
    }

    /// A day key (yyyy-MM-dd, the phone's fixed format) as the start of that local day.
    static func date(dayKey: String) -> Date? { dayKeyFormatter.date(from: dayKey) }

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// A sleep stage key as its localized name.
    static func stageName(_ key: String) -> String {
        switch key {
        case "deep": return String(localized: "Deep sleep")
        case "rem": return String(localized: "REM sleep")
        case "awake": return String(localized: "Awake")
        default: return String(localized: "Light sleep")
        }
    }
}
