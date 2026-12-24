import Foundation
import StrandAnalytics
import WhoopStore

// JournalEffectsPass.swift — the daily pass's journal step: reads the journal and the mornings that followed,
// runs `JournalEffectEngine` for the last 90 days and for all days, and stores the rows in `behaviourEffect`.
// Screens and the coach on both platforms read only the stored rows (journal plan 2026-12-07, section E).
//
// The outcomes are resolved as every screen resolves them (`StoreReader.exploreSeries`: an import wins over the
// strap's own score per day), so an effect card and the measure's own page never disagree about a morning.
//
// The day convention is the journal's: what happened on day D is answered for D, the night after it ends on
// D + 1, and the body's outcome of that night is keyed D + 1 (lag 1). The night's sleep onset is keyed D, which is
// what `JournalObservations` expects for late caffeine and late meal.
//
// The engine runs only when its inputs changed (a fingerprint in the `journal.effects.v1` cursor) or a new day
// began, so a second pass on the same day with nothing new costs the reads alone.
//
// Analysis migration required: yes, carried by AI-40 (`RebuildStep.journalEffects`).

public enum JournalEffectsPass {

    public static let cursor = "journal.effects.v1"
    /// The recent window, in days.
    public static let recentDays = 90
    /// The outcome keys and the series that resolve them.
    static let resolvedOutcomes = ["recovery", "hrv", "rhr", "sleep_performance"]

    /// Journal answers whose days leave every comparison: sick, travel, jet lag and vaccination.
    public static let exclusionKeys = ["sick", "travel", "jet_lag", "vaccination"]

    /// The days `exclusionKeys` answered yes, and the day after a sick day or a vaccination (resting heart rate stays up
    /// for days after one, Quer et al. 2022). Shared with the hidden pattern search, which leaves them out the same way.
    public static func excludedDays(_ answers: [String: [String: Bool]]) -> Set<String> {
        var out = Set<String>()
        for key in exclusionKeys {
            for (day, yes) in answers[key] ?? [:] where yes {
                out.insert(day)
                if key == "sick" || key == "vaccination" { out.insert(WeeklyDigestEngine.addDays(day, 1)) }
            }
        }
        return out
    }

    /// Runs the step. Returns whether rows were written; `force` ignores the fingerprint (the rebuild).
    @discardableResult
    public static func run(reader: StoreReader, now: Date = Date(), force: Bool = false) async -> Bool {
        let today = StoreReader.localDayKey(now)
        let from = "2000-01-01"

        let dailyRows = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: today),
                                               computed: await reader.unionComputedDailyMetrics(from: from, to: today))
        let onsets = await sleepOnsets(reader: reader, from: from, now: now)
        let observations = await JournalObservations.read(reader: reader, from: from, to: today,
                                                          sleepOnsetByDay: onsets,
                                                          autoMissingIsNo: await autoMissing(store: reader.store))
        guard !observations.isEmpty else {
            if force { try? await reader.store.replaceBehaviourEffects([]) }
            return false
        }
        var outcomes: [String: [String: Double]] = [:]
        for key in resolvedOutcomes {
            let series = await reader.exploreSeries(key: key, source: "my-whoop", from: from, to: today,
                                                    dailyRows: dailyRows, suppressedSleepWakeDays: [])
            outcomes[key] = Dictionary(series.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        }
        let input = makeInput(observations: observations, dailyRows: dailyRows, onsets: onsets, outcomes: outcomes)

        let print = fingerprint(today: today, input: input)
        if !force, let stored = try? await reader.store.cursor(cursor), stored == print { return false }

        let recentFrom = WeeklyDigestEngine.addDays(today, -(recentDays - 1))
        let rows = JournalEffectEngine.rows(input, window: String(recentDays), from: recentFrom, today: today)
            + JournalEffectEngine.rows(input, window: "all", from: nil, today: today)
        do {
            try await reader.store.replaceBehaviourEffects(rows)
            try await reader.store.setCursor(cursor, print)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Input

    /// Builds the engine's input from the folded journal, the merged daily rows, the night onsets and the
    /// resolved outcome series. Pure, so the day convention is tested without a store.
    public static func makeInput(observations: [JournalObservation], dailyRows: [DailyMetric], onsets: [String: Int],
                                 outcomes resolved: [String: [String: Double]]) -> JournalEffectEngine.Input {
        var input = JournalEffectEngine.Input()
        input.outcomes = resolved.filter { !$0.value.isEmpty }

        var deepShare: [String: Double] = [:]
        for d in dailyRows {
            if let strain = d.strain { input.strainByDay[d.day] = strain }
            if let total = d.totalSleepMin, total > 0 {
                input.sleepMinutesByDay[d.day] = total
                if let deep = d.deepMin { deepShare[d.day] = deep / total * 100 }
            }
        }
        if !deepShare.isEmpty { input.outcomes["deep_share"] = deepShare }

        var feelings: [String: [String: Double]] = [:]
        var units: [String: String] = [:]
        var minutesByKey: [String: [String: Double]] = [:]
        for o in observations {
            if let unit = o.unit { units[o.behaviourId] = unit }
            // A duration is stored as a start and an end, not as an amount: its minutes are the amount.
            if o.answer == true, o.amount == nil, let minutes = o.durationMinutes, minutes > 0 {
                minutesByKey[o.behaviourId, default: [:]][o.day] = minutes
            }
            if JournalBehaviourCatalog.outcomeScales.contains(o.behaviourId), let scale = o.scale {
                feelings[o.behaviourId, default: [:]][o.day] = Double(scale)
            }
            if o.prefillOrigin == .yesterday {
                input.carried[JournalAnswers.key(of: o), default: []].insert(o.day)
            }
            let key = JournalAnswers.key(of: o)
            if o.answer == true, let last = o.lastTs, let onset = onsets[o.day], o.provenance != .derived {
                let hours = Double(onset - last) / 3600
                if hours >= -2 && hours <= 24 { input.hoursBeforeSleep[key, default: [:]][o.day] = hours }
            }
        }
        for (id, series) in feelings { input.outcomes[id] = series }

        for entry in JournalAnswers.entries(observations) {
            input.answers[entry.question, default: [:]][entry.day] = entry.answeredYes
            guard entry.answeredYes else { continue }
            if let amount = entry.numericValue, amount > 0 {
                input.amounts[entry.question, default: [:]][entry.day] =
                    amount / JournalInsights.amountStep(entry.question, unit: units[entry.question])
            } else if let minutes = minutesByKey[entry.question]?[entry.day] {
                input.amounts[entry.question, default: [:]][entry.day] =
                    minutes / JournalInsights.amountStep(entry.question, unit: JournalUnit.minutes.rawValue)
            }
        }
        for key in input.answers.keys {
            if let dot = key.lastIndex(of: "."), JournalBehaviourCatalog.outcomeScales.contains(String(key[..<dot])) {
                input.feelingKeys.insert(key)
            }
            // Timing for what has its own times; the derived late variants are timing already.
            if input.hoursBeforeSleep[key] != nil, JournalBehaviourCatalog.behaviour(key)?.kind != .derived {
                switch key {
                case "caffeine": input.lateHours[key] = JournalBehaviourCatalog.lateCaffeineHoursBeforeSleep
                case "alcohol", "nicotine": input.lateHours[key] = JournalBehaviourCatalog.lateAlcoholHoursBeforeSleep
                default: input.lateHours[key] = JournalBehaviourCatalog.lateMealHoursBeforeSleep
                }
            }
        }

        // Sick, travel, jet lag and vaccination days, and the day after a sick day or a vaccination (resting heart
        // rate stays up for days after one, Quer et al. 2022), leave every other comparison.
        input.exclusionKeys = Set(exclusionKeys)
        input.excludedDays = excludedDays(input.answers)

        if let prior = DoseResponsePriors.prior(for: .alcohol, outcome: "Charge") {
            input.priors["alcohol"] = ["recovery": prior.slopePerUnit]
        }
        return input
    }

    // MARK: - Reads

    /// The onset of each night's main sleep, keyed by the day the evening belongs to.
    static func sleepOnsets(reader: StoreReader, from: String, now: Date) async -> [String: Int] {
        await JournalSources.nights(reader: reader, from: from, now: now).onsets
    }

    /// Behaviours the wearer always records through a source, from the day the setting changed.
    static func autoMissing(store: WhoopStore) async -> [String: String] {
        var out: [String: String] = [:]
        for setting in (try? await store.journalBehaviourSettings()) ?? [] where setting.autoMissingIsNo {
            out[setting.id] = StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(setting.updatedTs)))
        }
        return out
    }

    // MARK: - Fingerprint

    /// FNV-1a over the day and every input value, so a changed answer, amount, time or outcome reruns the
    /// engine and nothing else does.
    static func fingerprint(today: String, input: JournalEffectEngine.Input) -> Int {
        var hash: UInt64 = 0xcbf29ce484222325
        func mix(_ s: String) {
            for byte in s.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            hash = (hash ^ 0x1F) &* 0x100000001b3
        }
        func mix(_ table: [String: [String: Double]]) {
            for key in table.keys.sorted() {
                mix(key)
                for (day, value) in table[key]!.sorted(by: { $0.key < $1.key }) { mix(day); mix(String(value)) }
            }
        }
        mix(today)
        mix(input.answers.mapValues { $0.mapValues { $0 ? 1.0 : 0.0 } })
        mix(input.amounts)
        mix(input.hoursBeforeSleep)
        mix(input.outcomes)
        mix(["strain": input.strainByDay, "sleep": input.sleepMinutesByDay])
        mix(input.carried.mapValues { Dictionary($0.map { ($0, 1.0) }, uniquingKeysWith: { a, _ in a }) })
        return Int(bitPattern: UInt(truncatingIfNeeded: hash))
    }
}
