import Foundation
import SwiftUI
import WidgetKit
import StrandDesign
import StrandWatchLink

// MARK: - What every complication reads
//
// The watch app keeps the phone's last bundle and its own unconfirmed entries (the optimistic ledger) in the
// App Group; the complications read both, so a glass of water logged on the wrist counts on the face at
// once and is never counted twice (the ledger drops an entry as soon as the bundle contains it). With no
// bundle yet (an older phone app), the scores come from the plain score snapshot.
//
// Nothing is computed here: every value is the phone's, resolved through the same honesty rule as the
// app (a calibrating, missing or aged-out score is a dash). Each value has ONE resolver below, and every
// family and widget goes through it, so two complications on one face cannot disagree.
struct ComplicationData {
    /// The App Group keys `WatchLink` writes (`WatchLink.bundleKey` / `ledgerKey` in the app target).
    static let bundleKey = "noop.watch.bundle"
    static let ledgerKey = "noop.watch.ledger"

    var bundle: WatchStateBundle?
    var ledger: WatchOptimisticLedger
    var snapshot: WatchScoreSnapshot?
    var fitness: FitnessWidgetSnapshot?
    var goals: GoalWidgetSnapshot?

    static func load() -> ComplicationData {
        let defaults = UserDefaults(suiteName: WatchScoreSnapshot.appGroupId)
        let bundle: WatchStateBundle? = defaults?.data(forKey: bundleKey).flatMap {
            try? WatchLinkCoder.decode(WatchStateBundle.self, kind: WatchStateBundle.kind, from: $0).payload
        }
        let ledger: WatchOptimisticLedger = defaults?.data(forKey: ledgerKey).flatMap {
            try? WatchLinkCoder.decoder().decode(WatchOptimisticLedger.self, from: $0)
        } ?? WatchOptimisticLedger()
        // The embedded snapshots are plain JSON, exactly as the phone's widget builders encode them.
        let decoder = JSONDecoder()
        let snapshot = bundle?.scoreSnapshot.flatMap { try? decoder.decode(WatchScoreSnapshot.self, from: $0) }
            ?? WatchScoreSnapshot.load()
        let fitness = bundle?.fitness.flatMap { try? decoder.decode(FitnessWidgetSnapshot.self, from: $0) }
        let goals = bundle?.goals.flatMap { try? decoder.decode(GoalWidgetSnapshot.self, from: $0) }
        return ComplicationData(bundle: bundle, ledger: ledger, snapshot: snapshot, fitness: fitness, goals: goals)
    }

    // MARK: Day

    static func dayKey(_ date: Date) -> String { WatchWrite.dayKey(for: date) }

    /// True when the scores have aged out at `date`. Nil snapshot is "nothing synced", handled apart.
    func isStale(at date: Date) -> Bool { snapshot?.isStale(now: date) ?? false }

    // MARK: Scores

    func readout(_ metric: ComplicationMetric, at date: Date) -> ScoreReadout {
        guard let s = snapshot else { return .missing }
        if s.isStale(now: date) { return .calibrating }
        switch metric {
        case .charge: return ScoreReadout(value: s.charge, calibrating: s.chargeCalibrating)
        case .effort: return ScoreReadout(value: s.effort, calibrating: s.effortCalibrating)
        case .rest: return ScoreReadout(value: s.rest, calibrating: s.restCalibrating)
        default: return .missing
        }
    }

    /// Effort as the phone prints it (0 to 21 or 0 to 100), when there is a value to print.
    func effortText(at date: Date) -> String? {
        guard case .value(let v) = readout(.effort, at: date) else { return nil }
        return snapshot?.effortShown ?? "\(v)"
    }

    /// Last night's line from the phone, while the scores are current.
    func sleepSummary(at date: Date) -> String? {
        guard let s = snapshot, !s.isStale(now: date), !s.sleepSummary.isEmpty else { return nil }
        return s.sleepSummary
    }

    // MARK: HRV

    /// Today's HRV against the usual range; nil value when today has none yet (never an earlier day's).
    func hrv(at date: Date) -> (value: Double?, usual: FitnessWidgetSnapshot.Usual?) {
        guard let f = fitness else { return (nil, nil) }
        var value: Double?
        if let i = f.days.lastIndex(of: Self.dayKey(date)), i < f.hrv.count { value = f.hrv[i] }
        return (value, f.hrvUsual)
    }

    // MARK: Water

    /// The phone's total for the day plus the wrist's unconfirmed glasses.
    func waterMl(at date: Date) -> Double { ledger.hydrationMl(bundle: bundle, day: Self.dayKey(date)) }
    var waterGoalMl: Double? { bundle?.hydration?.goalMl.flatMap { $0 > 0 ? $0 : nil } }
    var hasWater: Bool { bundle?.hydration != nil }

    // MARK: Next session

    /// The planned session, until an hour after its start.
    func nextSession(at date: Date) -> WatchStateBundle.NextSession? {
        guard let s = bundle?.nextSession else { return nil }
        if let at = s.at, at < date.addingTimeInterval(-3600) { return nil }
        return s
    }

    // MARK: Stress

    /// Today's stress trace, when the bundle is today's and something was scored.
    func stressTrace(at date: Date) -> WatchStateBundle.Trace? {
        guard let b = bundle, b.day == Self.dayKey(date), let t = b.stressTrace, t.lastValue != nil else { return nil }
        return t
    }

    func stressNow(at date: Date) -> Double? { stressTrace(at: date)?.lastValue }

    // MARK: Heart rate

    /// The strap's latest heart rate the phone sent today, with its time and the day's trace; the
    /// snapshot's figure when there is no trace. nil when nothing is from today.
    func heartRate(at date: Date) -> (bpm: Double, at: Date, trace: WatchStateBundle.Trace?)? {
        if let b = bundle, b.day == Self.dayKey(date), let t = b.hrTrace,
           let i = t.values.lastIndex(where: { $0 != nil }), let bpm = t.values[i] {
            return (bpm, t.start.addingTimeInterval(Double(i) * t.step), t)
        }
        if let snap = snapshot, let hr = snap.hr, Self.dayKey(snap.asOf) == Self.dayKey(date) {
            return (Double(hr), snap.asOf, nil)
        }
        return nil
    }

    // MARK: Goal

    /// The most important goal: the phone's goal list when the bundle carries it, else the snapshot's.
    var goal: ComplicationGoal? {
        if let g = goals?.goal(for: nil) {
            return ComplicationGoal(name: g.name, symbol: g.symbol, progress: g.progress, headline: g.headline,
                                    fraction: g.fraction)
        }
        if let g = snapshot?.goals?.first {
            return ComplicationGoal(name: g.name, symbol: g.symbol, progress: g.progress, headline: g.headline,
                                    fraction: g.fraction)
        }
        return nil
    }

    var goalList: [ComplicationGoal] {
        if let list = goals?.spotlight, !list.isEmpty {
            return list.map { ComplicationGoal(name: $0.name, symbol: $0.symbol, progress: $0.progress,
                                               headline: $0.headline, fraction: $0.fraction) }
        }
        if let list = goals?.goals, !list.isEmpty {
            return list.map { ComplicationGoal(name: $0.name, symbol: $0.symbol, progress: $0.progress,
                                               headline: $0.headline, fraction: $0.fraction) }
        }
        return (snapshot?.goals ?? []).map {
            ComplicationGoal(name: $0.name, symbol: $0.symbol, progress: $0.progress, headline: $0.headline,
                             fraction: $0.fraction)
        }
    }

    // MARK: Gallery preview

    /// A representative state for the face gallery only; never stored, never shown on a real face.
    static var preview: ComplicationData {
        let now = Date()
        let day = dayKey(now)
        let goal = WatchScoreSnapshot.Goal(name: "Runs", symbol: "figure.run", progress: "2/3", headline: "1 to go",
                                           stateWord: "On track", fraction: 0.67)
        let snapshot = WatchScoreSnapshot(charge: 74, chargeCalibrating: false, effort: 41, effortCalibrating: false,
                                          rest: nil, restCalibrating: true, hr: 58, sleepSummary: "7h 12m", asOf: now,
                                          scoreDay: day, goals: [goal])
        let start = Calendar.current.startOfDay(for: now)
        let stress: [Double?] = (0..<40).map { i -> Double? in 1.1 + 0.6 * sin(Double(i) * 0.3) }
        let heart: [Double?] = (0..<48).map { i -> Double? in 64 + 18 * sin(Double(i) * 0.25) + Double(i % 5) }
        let bundle = WatchStateBundle(
            day: day, generatedAt: now,
            stressTrace: WatchStateBundle.Trace(start: start, step: 900, values: stress),
            hrTrace: WatchStateBundle.Trace(start: now.addingTimeInterval(-47 * 600), step: 600, values: heart),
            hydration: WatchStateBundle.Hydration(day: day, totalMl: 1_250, goalMl: 2_500, presetsMl: [250]),
            nextSession: WatchStateBundle.NextSession(title: "Upper body", symbol: "dumbbell.fill",
                                                      at: now.addingTimeInterval(5_400), routineId: nil,
                                                      sportKey: nil))
        return ComplicationData(bundle: bundle, ledger: WatchOptimisticLedger(), snapshot: snapshot, fitness: nil,
                                goals: nil)
    }
}

/// One goal as a complication draws it, whichever payload it came from.
struct ComplicationGoal {
    var name: String
    var symbol: String
    var progress: String
    var headline: String
    var fraction: Double
}

// MARK: - Score read-out
//
// One place decides how a (value, calibrating) pair renders, so the families can never disagree and the
// honesty rule is enforced once.

/// How a single score is drawn: a real number, a calibrating dash, or simply absent.
enum ScoreReadout {
    case value(Int)
    case calibrating
    case missing

    /// A present number is `.value`; a nil number with its Calibrating flag is `.calibrating`; anything
    /// else is `.missing`. A number is never invented for a calibrating score.
    init(value: Double?, calibrating: Bool) {
        if let v = value {
            self = .value(Int(v.rounded()))
        } else if calibrating {
            self = .calibrating
        } else {
            self = .missing
        }
    }

    /// The fill (0...1) of a ring or gauge. Calibrating and missing read as an empty track.
    var fraction: Double {
        if case let .value(v) = self { return min(max(Double(v) / 100.0, 0), 1) }
        return 0
    }

    /// The number, or a dash for calibrating / missing.
    var numberText: String {
        if case let .value(v) = self { return "\(v)" }
        return "–"
    }

    var isValue: Bool {
        if case .value = self { return true }
        return false
    }
}

// MARK: - Timeline entry

struct NOOPEntry: TimelineEntry {
    let date: Date
    let data: ComplicationData
    /// The Smart Stack's hint of how much this moment matters; nil for ordinary complications.
    var relevance: TimelineEntryRelevance? = nil
    /// What the Smart Stack card shows at this moment.
    var focus: ComplicationMetric = .charge

    var snapshot: WatchScoreSnapshot? { data.snapshot }
}

enum NOOPTimeline {
    /// Now, and the next local midnight so the day's values (water, stress) roll over with the app closed.
    /// The app reloads the timelines whenever the phone's bundle or the wrist's entries change.
    static func standard(data: ComplicationData, now: Date = Date(),
                         focus: ComplicationMetric = .charge) -> Timeline<NOOPEntry> {
        let cal = Calendar.current
        var entries = [NOOPEntry(date: now, data: data, focus: focus)]
        if let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            entries.append(NOOPEntry(date: midnight, data: data, focus: focus))
        }
        let refresh = cal.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        return Timeline(entries: entries, policy: .after(refresh))
    }
}

/// The provider of every fixed complication.
struct NOOPProvider: TimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), data: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (NOOPEntry) -> Void) {
        completion(NOOPEntry(date: Date(), data: context.isPreview ? .preview : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NOOPEntry>) -> Void) {
        completion(NOOPTimeline.standard(data: .load()))
    }
}

// MARK: - Formatting

enum ComplicationFormat {
    /// "1.3" litres, the most a small face holds.
    static func litres(_ ml: Double) -> String {
        (ml / 1000).formatted(.number.precision(.fractionLength(1)))
    }

    static func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Stress on the shared 0 to 3 scale, to one decimal (`StressTrace.formatLevel`).
    static func stress(_ level: Double) -> String { StressTrace.formatLevel(level) }
}
