import Foundation
import StrandAnalytics
import WhoopStore

// JournalInsights.swift — what the journal screens on both platforms show from the stored effect rows: the
// "helps" and "holds back" cards, progress towards a first insight, the gentle hints, and the weekly look.
// Pure; the screens only render (journal plan 2026-12-07, sections 2.9 and 2.10). No streaks, no points.
//
// Analysis migration required: no. Reads the stored rows; computes nothing that is stored.

public enum JournalInsights {

    /// Whether a higher value of the outcome is the better one.
    public static func higherIsBetter(_ outcome: String) -> Bool { !["rhr", "tension", "muscle_soreness", "tiredness"].contains(outcome) }

    /// The body's outcomes in the order the cards list them, then the feelings.
    public static let outcomeOrder = ["recovery", "hrv", "rhr", "sleep_performance", "deep_share", "mood", "energy",
                                      "tension", "sleep_quality_felt", "tiredness", "muscle_soreness"]

    /// The stored figure a card shows: the adjusted difference when there is one, else the plain one.
    public static func shownDelta(_ row: BehaviourEffectRow) -> Double? { row.adjustedDelta ?? row.delta }

    public struct Cards: Codable, Equatable, Sendable {
        /// Behaviours that went with a better outcome, strongest first.
        public var helps: [BehaviourEffectRow]
        /// Behaviours that went with a worse outcome, strongest first.
        public var holdsBack: [BehaviourEffectRow]
    }

    /// The shown occurrence and amount rows, split by direction, for the body's outcomes or the feelings.
    public static func cards(_ rows: [BehaviourEffectRow], feelings: Bool) -> Cards {
        let wanted = feelings ? JournalBehaviourCatalog.outcomeScales : ["recovery", "hrv", "rhr", "sleep_performance", "deep_share"]
        var helps: [BehaviourEffectRow] = [], holds: [BehaviourEffectRow] = []
        for row in rows where row.shown && wanted.contains(row.outcome) && row.kind != "timing" {
            guard let delta = shownDelta(row), delta != 0 else { continue }
            let better = (delta > 0) == higherIsBetter(row.outcome)
            if better { helps.append(row) } else { holds.append(row) }
        }
        func strength(_ r: BehaviourEffectRow) -> Double { abs(r.cohensD ?? 0) + (r.stage == "clear" ? 10 : 0) }
        return Cards(helps: helps.sorted { strength($0) > strength($1) },
                     holdsBack: holds.sorted { strength($0) > strength($1) })
    }

    /// How far one behaviour is from its first insight.
    public struct Progress: Codable, Equatable, Sendable {
        public let behaviourId: String
        /// `tendency` or `clear`.
        public let nextStage: String
        public let daysNeeded: Int
        /// `with` (more days with it) or `without`.
        public let side: String
    }

    /// One line per behaviour still short of a stage, from its charge comparison (or its first outcome), fewest
    /// days needed first.
    public static func progress(_ rows: [BehaviourEffectRow]) -> [Progress] {
        var byId: [String: BehaviourEffectRow] = [:]
        for row in rows where row.kind == "occurrence" && row.daysToNextStage != nil && row.needsSide != nil {
            if let kept = byId[row.behaviourId], kept.outcome == "recovery" { continue }
            if byId[row.behaviourId] == nil || row.outcome == "recovery" { byId[row.behaviourId] = row }
        }
        return byId.values.compactMap { row -> Progress? in
            guard let days = row.daysToNextStage, let side = row.needsSide, !row.unchanged30 else { return nil }
            return Progress(behaviourId: row.behaviourId, nextStage: row.stage == "collecting" ? "tendency" : "clear",
                            daysNeeded: days, side: side)
        }.sorted { ($0.daysNeeded, $0.behaviourId) < ($1.daysNeeded, $1.behaviourId) }
    }

    public enum Hint: Equatable, Sendable {
        /// Most yes-days fall on two weekdays, so the weekday may be what shows.
        case weekdayPattern(String)
        /// More than half the answers were carried over from the day before.
        case mostlyCarried(String)
        /// The answer has not changed in 30 days, so no difference can show.
        case unchanged(String)
        /// Several entries have not changed in 30 days; one line says so instead of one line each.
        case unchangedSeveral(Int)
        /// More daily questions than are comfortable to answer.
        case manyQuestions(Int)
        /// Back after a pause; says nothing about the days missed.
        case welcomeBack
        /// Imported questions nobody has sorted yet; stays until they are sorted.
        case unsorted(Int)
        /// The catalogue grew since the wearer started; shown once, offers the new entries.
        case newInCatalogue(Int)
    }

    public static let manyQuestionsAbove = 15
    public static let pauseDays = 7
    /// At most this many hints about single entries, so the page opens on the questions and not on a wall of notes.
    public static let entryHintsShown = 2

    /// The hints for the journal page, the general ones first, then at most `entryHintsShown` about single entries,
    /// then the unchanged ones as one line when there are several.
    public static func hints(_ rows: [BehaviourEffectRow], dailyQuestionCount: Int, lastAnsweredDay: String?,
                             today: String, unsortedCount: Int = 0, newInCatalogue: Int = 0) -> [Hint] {
        var out: [Hint] = []
        if unsortedCount > 0 { out.append(.unsorted(unsortedCount)) }
        if let last = lastAnsweredDay, daysBetween(last, today) > pauseDays {
            out.append(.welcomeBack)
        }
        if newInCatalogue > 0 { out.append(.newInCatalogue(newInCatalogue)) }
        if dailyQuestionCount > manyQuestionsAbove { out.append(.manyQuestions(dailyQuestionCount)) }
        var seen = Set<String>()
        var entries: [Hint] = []
        var unchanged: [String] = []
        for row in rows.sorted(by: { $0.behaviourId < $1.behaviourId }) where row.kind == "occurrence" {
            guard !seen.contains(row.behaviourId) else { continue }
            if row.unchanged30 { unchanged.append(row.behaviourId); seen.insert(row.behaviourId); continue }
            if row.shown, let share = row.weekdayShare, share > 0.7 {
                entries.append(.weekdayPattern(row.behaviourId)); seen.insert(row.behaviourId); continue
            }
            if row.shown, let share = row.carriedShare, share > 0.5 {
                entries.append(.mostlyCarried(row.behaviourId)); seen.insert(row.behaviourId)
            }
        }
        out.append(contentsOf: entries.prefix(entryHintsShown))
        if unchanged.count == 1 { out.append(.unchanged(unchanged[0])) }
        if unchanged.count > 1 { out.append(.unchangedSeveral(unchanged.count)) }
        return out
    }

    /// The asked entries ordered by how little they show, for "too many questions": first those unchanged for
    /// 30 days, then those whose largest difference on any outcome is smallest, then those with nothing measured
    /// yet. The wearer turns off from the top.
    public static func leastDifferenceFirst(_ ids: [String], rows: [BehaviourEffectRow]) -> [String] {
        var unchanged = Set<String>()
        var largest: [String: Double] = [:]
        for row in rows where row.kind == "occurrence" {
            if row.unchanged30 { unchanged.insert(row.behaviourId) }
            guard let d = row.cohensD, d.isFinite else { continue }
            largest[row.behaviourId] = max(largest[row.behaviourId] ?? 0, abs(d))
        }
        func rank(_ id: String) -> (Int, Double, String) {
            if unchanged.contains(id) { return (0, 0, id) }
            if let d = largest[id] { return (1, d, id) }
            return (2, 0, id)
        }
        return ids.sorted { rank($0) < rank($1) }
    }

    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = StoreReader.localDay(fromKey: a), let y = StoreReader.localDay(fromKey: b) else { return 0 }
        return Calendar(identifier: .gregorian).dateComponents([.day], from: x, to: y).day ?? 0
    }

    // MARK: - Per-unit cards

    /// The step an amount is compared in, so a card reads in a step a person would take: caffeine per 100 mg, a
    /// drink per drink, a supplement per its smallest usual dose, minutes per ten. Before, everything but caffeine
    /// was per milligram or minute as logged, which wrote "Mood 0.02 higher for each unit more". An own entry, or a
    /// catalogue entry without usual doses, takes the step of its unit; an amount without a unit stays per one.
    public static func amountStep(_ key: String, unit: String? = nil) -> Double {
        let def = JournalBehaviourCatalog.behaviour(key)
        if key == "caffeine" { return 100 }
        let resolved = def?.unit ?? unit.flatMap(JournalUnit.init(rawValue:))
        switch resolved {
        case .drinks?: return 1
        case .minutes?: return 10
        case let other?:
            if let usual = def?.presets.map(\.amount).filter({ $0 > 0 }).min() { return usual }
            switch other {
            case .mg, .g: return 10
            case .ug: return 100
            case .iu: return 1000
            case .ml: return 250
            case .drinks, .minutes: return 1
            }
        case nil: return 1
        }
    }

    /// The step written with its unit in the app's language ("200 mg", "10 min", "1 drink", "0,5 mg").
    public static func stepText(_ key: String, unit: String?, languageTag: String) -> String {
        let step = amountStep(key, unit: unit)
        let number = stepNumber(step, languageTag: languageTag)
        guard let resolved = JournalBehaviourCatalog.behaviour(key)?.unit ?? unit.flatMap(JournalUnit.init(rawValue:))
        else { return number }
        return number + " " + JournalBehaviourNames.unitName(resolved, count: step, languageTag: languageTag)
    }

    static func stepNumber(_ value: Double, languageTag: String) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: languageTag)
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// A stored per-unit row as the dose card's reading: alcohol per drink, caffeine per 100 mg. The curve is the
    /// stored slope over 0 to `DoseResponseEngine.maxCurveDose` steps; while the wearer's days weigh less than the
    /// prior the card says it is mostly typical.
    public static func doseResponse(_ row: BehaviourEffectRow, outcomeName: String) -> DoseResponse? {
        guard row.kind == "amount", let slope = row.adjustedDelta ?? row.delta else { return nil }
        let behaviour: DosedBehavior
        switch row.behaviourId {
        case "alcohol": behaviour = .alcohol
        case "caffeine": behaviour = .caffeine
        default: return nil
        }
        let prior = behaviour == .alcohol && row.outcome == "recovery"
            ? DoseResponsePriors.prior(for: .alcohol, outcome: "Charge")?.slopePerUnit ?? 0 : 0
        let weight = Double(row.nWith) / (Double(row.nWith) + JournalEffectEngine.priorWeightDays)
        let priorDominated = weight < 0.5 && prior != 0
        let contradicts = !priorDominated && prior != 0 && slope != 0 && (slope > 0) != (prior > 0)
        let confidence: ScoreConfidence = row.stage == "clear" ? .solid : row.stage == "tendency" ? .building : .calibrating
        let curve = (0...DoseResponseEngine.maxCurveDose).map { DoseCurvePoint(dose: $0, outcomeDelta: Double($0) * slope) }
        return DoseResponse(behavior: behaviour, outcome: outcomeName, perUnit: slope, userSlope: nil, priorSlope: prior,
                            weight: weight, nUser: row.nWith, priorDominated: priorDominated, contradictsPrior: contradicts,
                            confidence: confidence, curve: curve)
    }

    // MARK: - Coach

    /// English outcome names for the coach.
    static let coachOutcome: [String: String] = [
        "recovery": "next-morning Charge", "hrv": "overnight HRV", "rhr": "resting heart rate",
        "sleep_performance": "Rest score", "deep_share": "deep-sleep share", "mood": "mood", "energy": "energy",
        "tension": "tension", "sleep_quality_felt": "felt sleep quality", "muscle_soreness": "muscle soreness",
        "tiredness": "tiredness",
    ]

    /// Plain English sentences for the coach from the shown rows, strongest first. `name` gives each key's
    /// English name; `allowed` filters keys the wearer keeps private. Never a cause, only what went together.
    public static func coachLines(_ rows: [BehaviourEffectRow], name: (String) -> String, allowed: (String) -> Bool,
                                  limit: Int) -> [String] {
        let shown = rows.filter { $0.shown && $0.kind != "timing" && allowed($0.behaviourId) }
            .sorted { (abs($0.cohensD ?? 0) + ($0.stage == "clear" ? 10 : 0)) > (abs($1.cohensD ?? 0) + ($1.stage == "clear" ? 10 : 0)) }
        return shown.prefix(limit).compactMap { r in
            guard let delta = shownDelta(r), let outcome = coachOutcome[r.outcome] else { return nil }
            let unit = r.outcome == "hrv" ? " ms" : r.outcome == "rhr" ? " bpm" : ""
            let size = String(format: "%.1f", abs(delta)) + unit
            let direction = delta > 0 ? "higher" : "lower"
            let per = r.kind == "amount" ? " per unit" : " on days with it"
            let strength = r.stage == "clear" ? "clear" : "a first tendency"
            return "\(name(r.behaviourId)): \(outcome) \(size) \(direction)\(per) (\(strength), \(r.nWith) days with, \(r.nWithout) without)."
        }
    }

    /// The coach's lines named as the coach reads them: own entries by the wearer's name, the rest in English,
    /// and entries kept from the coach left out unless the wearer allowed sensitive logs. One rule for every
    /// platform's coach.
    public static func coachLines(_ rows: [BehaviourEffectRow], entries: [JournalBook.Entry], includePrivate: Bool,
                                  limit: Int) -> [String] {
        let byId = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func base(_ key: String) -> String { key.split(separator: ".").first.map(String.init) ?? key }
        return coachLines(rows, name: { key in
            let entry = byId[base(key)]
            return entry?.custom == true ? (entry?.name ?? key) : JournalAnswers.displayName(key, languageTag: "en")
        }, allowed: { key in includePrivate || byId[base(key)]?.coachPrivate != true }, limit: limit)
    }

    // MARK: - Weekly look

    public struct WeekTotal: Codable, Equatable, Sendable {
        public let behaviourId: String
        public let days: Int
        public let amount: Double?
        public let unit: String?
    }

    public struct WeekSummary: Codable, Equatable, Sendable {
        public let from: String
        public let to: String
        public let daysAnswered: Int
        public let moodAverage: Double?
        public let energyAverage: Double?
        public let tensionAverage: Double?
        /// The behaviours of the week by the days they happened, most first (feelings left out).
        public let totals: [WeekTotal]
        /// The strongest effect shown right now, for one sentence.
        public let highlight: BehaviourEffectRow?
    }

    /// The week from Monday through `sunday`'s day (or any seven days ending on `to`).
    public static func week(to: String, observations: [JournalObservation], effects: [BehaviourEffectRow])
        -> WeekSummary {
        let from = WeeklyDigestEngine.addDays(to, -6)
        let week = observations.filter { $0.day >= from && $0.day <= to }
        func average(_ id: String) -> Double? {
            let values = week.filter { $0.behaviourId == id }.compactMap(\.scale).map(Double.init)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        var totals: [String: (days: Int, amount: Double?, unit: String?)] = [:]
        for o in week where o.answer == true && !JournalBehaviourCatalog.outcomeScales.contains(o.behaviourId) {
            let key = JournalAnswers.key(of: o)
            var t = totals[key] ?? (0, nil, o.unit)
            t.days += 1
            if let amount = o.amount { t.amount = (t.amount ?? 0) + amount }
            totals[key] = t
        }
        let cards = cards(effects.filter { $0.window == String(JournalEffectsPass.recentDays) }, feelings: false)
        return WeekSummary(
            from: from, to: to, daysAnswered: Set(week.map(\.day)).count,
            moodAverage: average("mood"), energyAverage: average("energy"), tensionAverage: average("tension"),
            totals: totals.map { WeekTotal(behaviourId: $0.key, days: $0.value.days, amount: $0.value.amount, unit: $0.value.unit) }
                .sorted { ($1.days, $0.behaviourId) < ($0.days, $1.behaviourId) },
            highlight: cards.helps.first ?? cards.holdsBack.first)
    }
}
