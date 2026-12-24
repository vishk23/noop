import Foundation
import WhoopStore

// JournalObservations.swift — one answer per day and behaviour, from every place the journal is kept.
//
// The journal has two stores: the old `journal` table (question text, yes/no, an optional number; every
// WHOOP import and every answer given before the journal became entries) and `journalEvent` (behaviour id,
// amount, time, duration, scale, source). This is the one reader that folds both into what a screen, a goal,
// the coach or the effect analysis is allowed to call the day's answer, so no two of them can disagree.
//
// Rules, in order:
// - A question wording resolves through the wearer's decision first, then `JournalWordingTable`; a wording
//   neither knows stays its own entry under `unknownKey(for:)`, exactly as the old reader showed it.
// - The wearer's own events decide. A day the wearer marked "no" is no, whatever a source measured.
// - Otherwise an answer from the old table decides, NOOP's own rows before imported ones.
// - Measured events only answer a day nobody answered; they add to the wearer's own yes when they are not
//   the same thing seen twice (another source, within 30 minutes, amounts within 20 %).
// - Late caffeine and a late meal are derived from times when no one answered them.
//
// Analysis migration required: no. Nothing reads this yet; the switch of the readers is AI-40's.

/// The day's answer for one behaviour.
public struct JournalObservation: Equatable, Sendable {
    /// Who gave the answer that decided the day.
    public enum Provenance: String, Sendable {
        /// An event the wearer entered (directly, by a stack, by confirming a prefill).
        case wearer
        /// An answer in the old table written by NOOP's own journal.
        case legacyNative
        /// An answer from an import (old table or import events).
        case imported
        /// Only measured sources (Apple Health, the food log, workouts).
        case measured
        /// Worked out from other answers' times (late caffeine, late meal).
        case derived
    }

    public let day: String
    /// A catalogue or own behaviour id, or `JournalObservations.unknownKey(for:)` for an unsorted wording.
    public let behaviourId: String
    /// Yes or no; nil for a feeling scale, which carries `scale`, `low` and `high` instead.
    public var answer: Bool?
    public var amount: Double?
    public var unit: String?
    /// How many events made up the yes (three coffees = 3).
    public var count: Int
    public var firstTs: Int?
    public var lastTs: Int?
    public var durationMinutes: Double?
    /// 1...5 for a feeling scale the wearer rated.
    public var scale: Int?
    /// For a feeling: whether the day was at the low end (scale 1 or 2, or an imported low question answered
    /// yes) and at the high end (scale 4 or 5, or an imported high question answered yes).
    public var low: Bool?
    public var high: Bool?
    public var sources: [String]
    public var provenance: Provenance
    /// For a wearer answer: how it was entered (taken from yesterday, from data, changed).
    public var prefillOrigin: JournalEvent.Origin?
    public var note: String?
    /// The old-table wordings that fed this answer, for the tidy-up and the export.
    public var wordings: [String]

    public init(day: String, behaviourId: String, answer: Bool?, amount: Double? = nil, unit: String? = nil,
                count: Int = 0, firstTs: Int? = nil, lastTs: Int? = nil, durationMinutes: Double? = nil,
                scale: Int? = nil, low: Bool? = nil, high: Bool? = nil, sources: [String] = [],
                provenance: Provenance, prefillOrigin: JournalEvent.Origin? = nil, note: String? = nil,
                wordings: [String] = []) {
        self.day = day
        self.behaviourId = behaviourId
        self.answer = answer
        self.amount = amount
        self.unit = unit
        self.count = count
        self.firstTs = firstTs
        self.lastTs = lastTs
        self.durationMinutes = durationMinutes
        self.scale = scale
        self.low = low
        self.high = high
        self.sources = sources
        self.provenance = provenance
        self.prefillOrigin = prefillOrigin
        self.note = note
        self.wordings = wordings
    }
}

/// Where a question wording points.
public enum JournalWordingResolution: Equatable, Sendable {
    case behaviour(String, JournalQualifier?)
    /// The wearer chose to ignore this wording.
    case ignored
    /// Nobody has sorted it yet.
    case unknown
}

/// Resolves question wordings: the wearer's decisions first, then the built-in table.
public struct JournalWordingResolver: Sendable {
    private let decisions: [String: JournalWordingDecision]

    /// The resolver of the latest store read (`JournalObservations.read`), for code that compares a stored
    /// question without reading the store itself (a goal counting its habit). Starts with the table alone.
    public static var latest: JournalWordingResolver {
        latestLock.lock(); defer { latestLock.unlock() }
        return latestValue
    }
    static func remember(_ resolver: JournalWordingResolver) {
        latestLock.lock(); latestValue = resolver; latestLock.unlock()
    }
    private static let latestLock = NSLock()
    nonisolated(unsafe) private static var latestValue = JournalWordingResolver(decisions: [])

    /// Behaviours merged into another, to the one they were merged into.
    private let merges: [String: String]

    public init(decisions: [JournalWordingDecision], merges: [String: String] = [:]) {
        self.decisions = Dictionary(decisions.map { ($0.wordingNorm, $0) }, uniquingKeysWith: { _, last in last })
        self.merges = merges
    }

    /// The wearer's decisions and merges as the store holds them.
    public static func load(store: WhoopStore) async -> JournalWordingResolver {
        let settings = (try? await store.journalBehaviourSettings()) ?? []
        return JournalWordingResolver(decisions: (try? await store.journalWordingDecisions()) ?? [],
                                      merges: mergeMap(settings))
    }

    /// The merge links of the wearer's settings.
    public static func mergeMap(_ settings: [JournalBehaviourSetting]) -> [String: String] {
        Dictionary(settings.compactMap { s in s.mergedInto.map { (s.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    /// The behaviour an id counts under: itself, or the end of its merge chain. A loop stops where it closes.
    public func survivor(_ id: String) -> String {
        var current = id
        var seen: Set<String> = [id]
        while let next = merges[current], seen.insert(next).inserted { current = next }
        return current
    }

    /// Ids merged (directly or through a chain) into `id`.
    public func merged(into id: String) -> [String] {
        merges.keys.filter { $0 != id && survivor($0) == id }.sorted()
    }

    public func resolve(_ wording: String) -> JournalWordingResolution {
        switch place(wording) {
        case .behaviour(let id, let qualifier): return .behaviour(survivor(id), qualifier)
        case let other: return other
        }
    }

    /// Where a wording points before merges, and who put it there.
    public enum Origin: String, Codable, Sendable {
        /// The built-in table of export wordings.
        case table
        /// The wording is a catalogue name in some language.
        case name
        case user
        case coach
        case adopted
    }

    /// Who sorted a wording, nil while it is unsorted or released.
    public func origin(of wording: String) -> Origin? {
        if let decision = decisions[JournalRead.normalize(wording)] {
            switch decision.origin {
            case .user: return .user
            case .coach: return .coach
            case .adopted: return .adopted
            case .released: return nil
            }
        }
        if JournalWordingTable.target(for: wording) != nil { return .table }
        if JournalBehaviourNames.id(forName: wording) != nil { return .name }
        return nil
    }

    /// Where a wording points before merges.
    public func unmergedPlace(_ wording: String) -> JournalWordingResolution { place(wording) }

    private func place(_ wording: String) -> JournalWordingResolution {
        let key = JournalRead.normalize(wording)
        if let decision = decisions[key] {
            // Released: unsorted again, whatever the table says.
            if decision.origin == .released { return .unknown }
            guard let id = decision.behaviourId else { return .ignored }
            return .behaviour(id, decision.qualifier.flatMap(JournalQualifier.init(rawValue:)))
        }
        if let target = JournalWordingTable.target(for: wording) {
            return .behaviour(target.behaviourId, target.qualifier)
        }
        // A wording that is a catalogue name in any language ("Sauna", NOOP's own export) is that entry.
        if let id = JournalBehaviourNames.id(forName: wording) { return .behaviour(id, nil) }
        return .unknown
    }
}

public enum JournalObservations {

    /// The key an unsorted wording is kept under, so it still shows and counts as its own entry.
    public static func unknownKey(for wording: String) -> String { "question:" + wording }

    /// Two events from different sources closer than this, with amounts within `duplicateAmountShare`, are
    /// one event seen twice.
    public static let duplicateWindowSeconds = 30 * 60
    public static let duplicateAmountShare = 0.2

    /// Wearer sources: what the wearer entered, directly or through the adoption of the old stores.
    static func isWearer(_ source: String) -> Bool {
        source == JournalEvent.Source.manual || source == JournalEvent.Source.adopted
    }

    static func isImport(_ source: String) -> Bool { source == JournalEvent.Source.whoopImport }

    /// The journal day a moment belongs to: after midnight but before the night's main sleep still counts
    /// to the evening before (a coffee at 00:30 belongs to the day that ended in bed). `mainSleepOnset` is
    /// the onset of the main sleep of the night around `ts` (before or after midnight); without one the day
    /// turns at 04:00.
    public static func day(forTimestamp ts: Int, mainSleepOnset: Int?) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(ts))
        let key = StoreReader.localDayKey(date)
        guard let midnight = StoreReader.localDay(fromKey: key) else { return key }
        let sinceMidnight = date.timeIntervalSince(midnight)
        let midnightTs = Int(midnight.timeIntervalSince1970)
        let turn: Int
        if let onset = mainSleepOnset, onset >= midnightTs, onset <= midnightTs + 12 * 3600 {
            turn = onset - midnightTs
        } else if let onset = mainSleepOnset, onset < midnightTs, onset >= midnightTs - 12 * 3600 {
            // Asleep before midnight: whatever happens after it is the new day's.
            turn = 0
        } else {
            turn = 4 * 3600
        }
        guard sinceMidnight < TimeInterval(turn),
              let previous = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: midnight) else {
            return key
        }
        return StoreReader.localDayKey(previous)
    }

    // MARK: - Build

    /// Folds both stores into one observation per day and behaviour, sorted by day then id.
    ///
    /// - Parameters:
    ///   - imported: old-table rows of the import namespaces, in the order the store returned them.
    ///   - native: old-table rows NOOP's own journal wrote.
    ///   - sleepOnsetByDay: the onset (unix seconds) of the main sleep that ended each day's evening, keyed by
    ///     the day the evening belongs to; feeds late caffeine and late meal.
    ///   - autoMissingIsNo: behaviours set to "Usually no", with the first day that holds. From then on a day in
    ///     `range` with nothing recorded is a no: for a behaviour a source records, always; for one only the wearer
    ///     answers, only on a day they answered something in the journal (`fillMissing`).
    public static func build(imported: [JournalEntry], native: [JournalEntry], events: [JournalEvent],
                             resolver: JournalWordingResolver, sleepOnsetByDay: [String: Int] = [:],
                             autoMissingIsNo: [String: String] = [:],
                             range: (from: String, to: String)? = nil) -> [JournalObservation] {
        let legacy = legacyAnswers(imported: imported, native: native, resolver: resolver)
        var eventsByKey: [String: [JournalEvent]] = [:]
        for var event in events {
            // A merged behaviour's events count under the survivor; its own rows keep their id, so a split restores it.
            event.behaviourId = resolver.survivor(event.behaviourId)
            eventsByKey[bucket(event.day, event.behaviourId), default: []].append(event)
        }

        var out: [String: JournalObservation] = [:]
        for key in Set(legacy.keys).union(eventsByKey.keys) {
            let (day, id) = split(key)
            if let observation = combine(day: day, id: id, events: eventsByKey[key] ?? [], legacy: legacy[key]) {
                out[key] = observation
            }
        }
        derive(into: &out, sleepOnsetByDay: sleepOnsetByDay)
        if let range { fillMissing(into: &out, autoMissingIsNo: autoMissingIsNo, range: range) }
        return out.values.sorted { ($0.day, $0.behaviourId) < ($1.day, $1.behaviourId) }
    }

    /// The observations of one day, by behaviour id.
    public static func byBehaviour(_ observations: [JournalObservation], day: String) -> [String: JournalObservation] {
        Dictionary(observations.filter { $0.day == day }.map { ($0.behaviourId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Old table

    struct LegacyAnswer {
        var answer: Bool
        var low: Bool?
        var high: Bool?
        var amount: Double?
        var note: String?
        var wordings: [String]
        var native: Bool
    }

    static func legacyAnswers(imported: [JournalEntry], native: [JournalEntry],
                              resolver: JournalWordingResolver) -> [String: LegacyAnswer] {
        // Same row choice as the old reader: within a list the last row for a day and wording wins, and NOOP's
        // own row replaces an imported one with the same day and wording.
        var rows: [String: (entry: JournalEntry, native: Bool)] = [:]
        for entry in imported { rows[bucket(entry.day, entry.question)] = (entry, false) }
        for entry in native { rows[bucket(entry.day, entry.question)] = (entry, true) }

        var out: [String: LegacyAnswer] = [:]
        for (_, row) in rows.sorted(by: { $0.key < $1.key }) {
            let entry = row.entry
            let id: String
            var qualifier: JournalQualifier?
            switch resolver.resolve(entry.question) {
            case .ignored: continue
            case .unknown: id = unknownKey(for: entry.question)
            case .behaviour(let behaviour, let q): id = behaviour; qualifier = q
            }
            let key = bucket(entry.day, id)
            var answer = out[key] ?? LegacyAnswer(answer: false, wordings: [], native: row.native)
            if out[key] != nil, answer.native != row.native {
                // NOOP's own answer for a behaviour outranks every imported wording of it.
                if answer.native { continue }
                answer = LegacyAnswer(answer: false, wordings: [], native: true)
            }
            answer.answer = answer.answer || entry.answeredYes
            switch qualifier {
            case .low?: answer.low = (answer.low ?? false) || entry.answeredYes
            case .high?: answer.high = (answer.high ?? false) || entry.answeredYes
            case nil: break
            }
            // Two wordings of one behaviour on one day are two questions about the same thing (an export can ask
            // the same intake twice), so their amounts never add up: the larger one stands (owner decision
            // 2026-12-07). Separate intakes live in the event store and do add up there.
            if let value = entry.numericValue { answer.amount = max(answer.amount ?? value, value) }
            if answer.note == nil { answer.note = entry.notes }
            answer.wordings.append(entry.question)
            out[key] = answer
        }
        return out
    }

    // MARK: - One day, one behaviour

    static func tier(_ source: String) -> Int {
        isWearer(source) ? 0 : isImport(source) ? 1 : 2
    }

    static func combine(day: String, id: String, events: [JournalEvent], legacy: LegacyAnswer?) -> JournalObservation? {
        let isFeeling = JournalBehaviourCatalog.behaviour(id)?.isFeeling ?? false
        let wearer = events.filter { isWearer($0.source) }
        let imports = events.filter { isImport($0.source) }
        let measured = events.filter { !isWearer($0.source) && !isImport($0.source) }

        if isFeeling {
            return feeling(day: day, id: id, wearer: wearer + imports, legacy: legacy)
        }

        // The wearer's own events decide; a "no" from the wearer with no yes beside it is final.
        if !wearer.isEmpty {
            let yes = wearer.filter(\.answer)
            if yes.isEmpty {
                let latest = wearer.max { $0.updatedTs < $1.updatedTs }!
                return JournalObservation(day: day, behaviourId: id, answer: false, sources: sources(wearer),
                                          provenance: .wearer, prefillOrigin: latest.prefillOrigin,
                                          note: latest.note, wordings: legacy?.wordings ?? [])
            }
            var observation = merged(day: day, id: id, events: yes + imports.filter(\.answer) + measured.filter(\.answer),
                                     provenance: .wearer)
            observation.prefillOrigin = yes.max { $0.updatedTs < $1.updatedTs }?.prefillOrigin
            observation.wordings = legacy?.wordings ?? []
            return observation
        }

        // An answer in the old table, or an imported event, decides next.
        if let legacy {
            var observation: JournalObservation
            if legacy.answer {
                observation = merged(day: day, id: id, events: imports.filter(\.answer) + measured.filter(\.answer),
                                     provenance: legacy.native ? .legacyNative : .imported)
                observation.answer = true
                if let amount = legacy.amount { observation.amount = amount }
                observation.count = max(observation.count, 1)
                observation.sources = Array(Set(observation.sources + [legacySource(legacy)])).sorted()
            } else {
                observation = JournalObservation(day: day, behaviourId: id, answer: false,
                                                 sources: [legacySource(legacy)],
                                                 provenance: legacy.native ? .legacyNative : .imported)
            }
            observation.note = legacy.note
            observation.wordings = legacy.wordings
            return observation
        }
        if !imports.isEmpty {
            let yes = imports.filter(\.answer)
            if yes.isEmpty {
                return JournalObservation(day: day, behaviourId: id, answer: false, sources: sources(imports),
                                          provenance: .imported)
            }
            return merged(day: day, id: id, events: yes + measured.filter(\.answer), provenance: .imported)
        }

        // Only measured sources.
        let yes = measured.filter(\.answer)
        if yes.isEmpty {
            guard !measured.isEmpty else { return nil }
            return JournalObservation(day: day, behaviourId: id, answer: false, sources: sources(measured),
                                      provenance: .measured)
        }
        return merged(day: day, id: id, events: yes, provenance: .measured)
    }

    static func feeling(day: String, id: String, wearer: [JournalEvent], legacy: LegacyAnswer?) -> JournalObservation? {
        if let rated = wearer.filter({ $0.scale != nil }).max(by: { $0.updatedTs < $1.updatedTs }), let scale = rated.scale {
            return JournalObservation(day: day, behaviourId: id, answer: nil, count: 1, firstTs: rated.ts,
                                      lastTs: rated.ts, scale: scale, low: scale <= 2, high: scale >= 4,
                                      sources: [rated.source], provenance: isWearer(rated.source) ? .wearer : .imported,
                                      prefillOrigin: rated.prefillOrigin, note: rated.note,
                                      wordings: legacy?.wordings ?? [])
        }
        guard let legacy else { return nil }
        return JournalObservation(day: day, behaviourId: id, answer: nil, low: legacy.low, high: legacy.high,
                                  sources: [legacySource(legacy)], provenance: legacy.native ? .legacyNative : .imported,
                                  note: legacy.note, wordings: legacy.wordings)
    }

    static func legacySource(_ legacy: LegacyAnswer) -> String {
        legacy.native ? JournalRead.nativeSource : JournalEvent.Source.whoopImport
    }

    static func sources(_ events: [JournalEvent]) -> [String] { Array(Set(events.map(\.source))).sorted() }

    /// Several yes events of one behaviour on one day: the same thing seen by two sources counts once (the
    /// higher-ranked source's copy is kept), everything else adds up.
    static func merged(day: String, id: String, events: [JournalEvent], provenance: JournalObservation.Provenance)
        -> JournalObservation {
        let ordered = events.sorted { (tier($0.source), -$0.updatedTs, $0.id) < (tier($1.source), -$1.updatedTs, $1.id) }
        var kept: [JournalEvent] = []
        for event in ordered where !kept.contains(where: { isDuplicate($0, event) }) { kept.append(event) }

        let unit = kept.compactMap(\.unit).first
        let amounts = kept.filter { $0.unit == unit }.compactMap(\.amount)
        let times = kept.compactMap(\.ts)
        var duration = 0.0
        var hasDuration = false
        for event in kept {
            if event.unit == JournalUnit.minutes.rawValue, let minutes = event.amount {
                duration += minutes; hasDuration = true
            } else if let start = event.ts, let end = event.endTs, end > start {
                duration += Double(end - start) / 60; hasDuration = true
            }
        }
        return JournalObservation(day: day, behaviourId: id, answer: true,
                                  amount: amounts.isEmpty ? nil : amounts.reduce(0, +), unit: amounts.isEmpty ? nil : unit,
                                  count: kept.count, firstTs: times.min(), lastTs: times.max(),
                                  durationMinutes: hasDuration ? duration : nil, sources: sources(kept),
                                  provenance: provenance, note: kept.compactMap(\.note).first)
    }

    /// One event seen by two sources. An event without a time matches any time: a coffee the wearer logged
    /// without one is the same coffee a source recorded that day, if the amounts agree.
    static func isDuplicate(_ a: JournalEvent, _ b: JournalEvent) -> Bool {
        guard a.source != b.source else { return false }
        if let ta = a.ts, let tb = b.ts, abs(ta - tb) > duplicateWindowSeconds { return false }
        switch (a.amount, b.amount) {
        case (nil, nil): return true
        case let (x?, y?):
            guard a.unit == b.unit else { return false }
            let larger = max(abs(x), abs(y))
            return larger == 0 || abs(x - y) / larger <= duplicateAmountShare
        default: return false
        }
    }

    // MARK: - Derived

    static let foodTimeIds: Set<String> = ["breakfast", "lunch", "dinner", "snacks", "late_meal"]

    static func derive(into out: inout [String: JournalObservation], sleepOnsetByDay: [String: Int]) {
        let days = Set(out.values.map(\.day))
        for day in days {
            let onset = sleepOnsetByDay[day]
            // Late caffeine, from the last caffeine of the day.
            if out[bucket(day, "caffeine_late")] == nil, let caffeine = out[bucket(day, "caffeine")] {
                var late: Bool?
                if caffeine.answer == false {
                    late = false
                } else if let last = caffeine.lastTs {
                    if let onset {
                        late = Double(last) >= Double(onset) - JournalBehaviourCatalog.lateCaffeineHoursBeforeSleep * 3600
                    } else if let midnight = StoreReader.localDay(fromKey: day) {
                        late = last - Int(midnight.timeIntervalSince1970) >= JournalBehaviourCatalog.lateCaffeineFallbackMinuteOfDay * 60
                    }
                }
                if let late {
                    out[bucket(day, "caffeine_late")] = JournalObservation(
                        day: day, behaviourId: "caffeine_late", answer: late, count: late ? 1 : 0,
                        lastTs: late ? caffeine.lastTs : nil, sources: caffeine.sources, provenance: .derived)
                }
            }
            // Late alcohol, from the last drink of the day, only when the night's sleep onset is known.
            if out[bucket(day, "alcohol_late")] == nil, let alcohol = out[bucket(day, "alcohol")] {
                var late: Bool?
                if alcohol.answer == false {
                    late = false
                } else if let last = alcohol.lastTs, let onset {
                    late = Double(last) >= Double(onset) - JournalBehaviourCatalog.lateAlcoholHoursBeforeSleep * 3600
                }
                if let late {
                    out[bucket(day, "alcohol_late")] = JournalObservation(
                        day: day, behaviourId: "alcohol_late", answer: late, count: late ? 1 : 0,
                        lastTs: late ? alcohol.lastTs : nil, sources: alcohol.sources, provenance: .derived)
                }
            }
            // Long nap, from the nap's minutes.
            if out[bucket(day, "nap_long")] == nil, let nap = out[bucket(day, "nap")] {
                var long: Bool?
                if nap.answer == false {
                    long = false
                } else if let minutes = nap.durationMinutes ?? (nap.unit == JournalUnit.minutes.rawValue ? nap.amount : nil) {
                    long = minutes >= JournalBehaviourCatalog.longNapMinutes
                }
                if let long {
                    out[bucket(day, "nap_long")] = JournalObservation(
                        day: day, behaviourId: "nap_long", answer: long, count: long ? 1 : 0,
                        lastTs: long ? nap.lastTs : nil, sources: nap.sources, provenance: .derived)
                }
            }
            // Late meal, from food with a time, only when the night's sleep onset is known.
            if out[bucket(day, "late_meal")] == nil, let onset {
                let times = foodTimeIds.compactMap { out[bucket(day, $0)] }.filter { $0.answer == true }.compactMap(\.lastTs)
                if let last = times.max() {
                    let late = Double(last) >= Double(onset) - JournalBehaviourCatalog.lateMealHoursBeforeSleep * 3600
                    out[bucket(day, "late_meal")] = JournalObservation(
                        day: day, behaviourId: "late_meal", answer: late, count: late ? 1 : 0, lastTs: late ? last : nil,
                        provenance: .derived)
                }
            }
        }
    }

    static func fillMissing(into out: inout [String: JournalObservation], autoMissingIsNo: [String: String],
                            range: (from: String, to: String)) {
        guard !autoMissingIsNo.isEmpty, var date = StoreReader.localDay(fromKey: range.from) else { return }
        // A behaviour no source records is answered only by the wearer, so its silence means no only on a day they
        // kept the journal: a day with no answer at all stays unknown, or a week without the journal would read as a
        // week of "no" for everything set to "Usually no" and show a direction that does not exist.
        let askedOnly = Set(autoMissingIsNo.keys.filter { (JournalBehaviourCatalog.behaviour($0)?.autoSources ?? []).isEmpty })
        let keptDays = Set(out.values.filter { [.wearer, .legacyNative, .imported].contains($0.provenance) }.map(\.day))
        let calendar = Calendar(identifier: .gregorian)
        var day = range.from
        while day <= range.to {
            for (id, since) in autoMissingIsNo where day >= since && out[bucket(day, id)] == nil
                && (!askedOnly.contains(id) || keptDays.contains(day)) {
                out[bucket(day, id)] = JournalObservation(day: day, behaviourId: id, answer: false, provenance: .measured)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
            day = StoreReader.localDayKey(next)
        }
    }

    // MARK: - Keys

    static func bucket(_ day: String, _ id: String) -> String { day + "\u{1F}" + id }

    static func split(_ key: String) -> (String, String) {
        let parts = key.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false)
        return (String(parts[0]), parts.count > 1 ? String(parts[1]) : "")
    }

    // MARK: - Store

    /// Reads both stores for `from` through `to` and folds them.
    public static func read(reader: StoreReader, from: String, to: String, sleepOnsetByDay: [String: Int] = [:],
                            autoMissingIsNo: [String: String] = [:]) async -> [JournalObservation] {
        var imported: [JournalEntry] = []
        for id in reader.importedReadIds {
            imported += (try? await reader.store.journalEntries(deviceId: id, from: from, to: to)) ?? []
        }
        let native = (try? await reader.store.journalEntries(deviceId: JournalRead.nativeSource, from: from, to: to)) ?? []
        let events = (try? await reader.store.journalEvents(from: from, to: to)) ?? []
        let resolver = await JournalWordingResolver.load(store: reader.store)
        JournalWordingResolver.remember(resolver)
        return build(imported: imported, native: native, events: events,
                     resolver: resolver, sleepOnsetByDay: sleepOnsetByDay,
                     autoMissingIsNo: autoMissingIsNo, range: (from, to))
    }
}
