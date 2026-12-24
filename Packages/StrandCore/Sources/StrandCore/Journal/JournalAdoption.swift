import Foundation
import WhoopStore

// JournalAdoption.swift — the one-time move of the older journal stores into entries (journal plan step 4).
//
// Before the journal became entries, one habit could live in four places: the question catalogue with its
// aliases (app preferences), the caffeine log (app preferences), dose rows (`metricSeries` under
// `noop-journal-dose`) and the mood check-in (`metricSeries` under `noop-mood`). This copies each into the
// new tables once, guarded by its own cursor, and leaves every original untouched so nothing is lost if a
// later release needs to look again.
//
// Every copied row carries a deterministic `(source, externalId)`, so even a second run without the cursor
// writes the same rows instead of duplicates; the cursor additionally keeps a second run from overwriting an
// adopted row the wearer has edited since. Wording decisions are only inserted where none exists.
//
// Analysis migration required: no by itself. This is a repair of stored INPUTS (the AnalysisRecipe rule's
// exception) with its own cursor; what changes derived values is the reader switch, shipped with AI-40.

public enum JournalAdoption {

    /// Cursor marking that the adoption ran. Bump the suffix only for a new, separately tested adoption.
    public static let cursor = "journal.adoption.v1"

    /// How far back answered behaviours are switched on for asking.
    public static let activeLookbackDays = 90

    /// One item of the old question catalogue (`journal.catalog.v2`), as the app hands it over.
    public struct LegacyCatalogItem: Equatable, Sendable {
        public let canonical: String
        public let displayName: String?
        /// The old item's unit label when it was a numeric item, nil for yes/no.
        public let numericUnit: String?
        public let isNumeric: Bool
        /// The old `JournalGroup` raw value.
        public let group: String
        public let hidden: Bool
        public let custom: Bool
        public let aliases: [String]

        public init(canonical: String, displayName: String?, isNumeric: Bool, numericUnit: String?, group: String,
                    hidden: Bool, custom: Bool, aliases: [String]) {
            self.canonical = canonical
            self.displayName = displayName
            self.isNumeric = isNumeric
            self.numericUnit = numericUnit
            self.group = group
            self.hidden = hidden
            self.custom = custom
            self.aliases = aliases
        }
    }

    /// One intake from the old caffeine log.
    public struct LegacyCaffeineIntake: Equatable, Sendable {
        public let id: String
        public let at: Date
        public let mg: Double?
        /// The Apple Health sample id when the intake came from there.
        public let externalId: String?

        public init(id: String, at: Date, mg: Double?, externalId: String?) {
            self.id = id
            self.at = at
            self.mg = mg
            self.externalId = externalId
        }
    }

    /// Storage ids of the old stores, kept here so the adoption does not depend on app code.
    public static let moodSource = "noop-mood"
    public static let moodKey = "mood"
    public static let doseSource = "noop-journal-dose"
    public static let alcoholDoseKey = "dose_alcohol"
    /// The old caffeine "dose" was a time-of-day bucket (0 morning, 1 midday, 2 after 14:00, 3 evening), not
    /// milligrams, so it becomes a late-caffeine answer and never an amount.
    public static let caffeineDoseKey = "dose_caffeine"
    public static let lateCaffeineBucket = 2

    /// What one run wrote, for the log.
    public struct Report: Equatable, Sendable {
        public var events = 0
        public var decisions = 0
        public var settings = 0
        public var skipped = false
    }

    /// The old catalogue group's category.
    public static func category(forLegacyGroup group: String) -> JournalBehaviourCategory {
        switch group {
        case "supplements": return .supplements
        case "nutrition": return .food
        case "lifestyle": return .life
        case "health": return .body
        case "behaviour": return .mind
        default: return .other
        }
    }

    /// The own-behaviour id for an old question nobody can map: stable for the same wording.
    public static func customId(for wording: String) -> String {
        // FNV-1a over UTF-16 code units: platform-neutral and stable across launches, unlike `hashValue`.
        var hash: UInt64 = 0xcbf29ce484222325
        for unit in JournalRead.normalize(wording).utf16 {
            hash ^= UInt64(unit)
            hash = hash &* 0x100000001b3
        }
        return "custom." + String(hash, radix: 16)
    }

    // MARK: - Pure parts

    /// Wording decisions and behaviour settings for the old catalogue. A canonical question the wording table
    /// knows keeps its catalogue behaviour and its aliases point there too; an unknown canonical with aliases
    /// or numbers, or a question the wearer added, becomes an own behaviour named as the wearer saw it.
    /// Unknown wordings without either are left for the tidy-up.
    public static func catalogPlan(_ items: [LegacyCatalogItem], now: Int)
        -> (decisions: [JournalWordingDecision], settings: [JournalBehaviourSetting]) {
        var decisions: [JournalWordingDecision] = []
        var settings: [String: JournalBehaviourSetting] = [:]
        for (index, item) in items.enumerated() {
            let target = JournalWordingTable.target(for: item.canonical)
            let id: String
            let qualifier: JournalQualifier?
            if let target {
                id = target.behaviourId
                qualifier = target.qualifier
            } else if item.custom || !item.aliases.isEmpty || item.isNumeric || item.displayName != nil {
                id = customId(for: item.canonical)
                qualifier = nil
                var captures: JournalCaptures = []
                if item.isNumeric { captures.insert(.amount) }
                settings[id] = JournalBehaviourSetting(
                    id: id, custom: true, nameOverride: item.displayName ?? item.canonical,
                    category: category(forLegacyGroup: item.group).rawValue,
                    capturesJSON: String(captures.rawValue), unit: item.numericUnit, active: !item.hidden,
                    sortIndex: index, updatedTs: now)
                decisions.append(.init(wordingNorm: JournalRead.normalize(item.canonical), wording: item.canonical,
                                       behaviourId: id, origin: .adopted, decidedTs: now))
            } else {
                continue
            }
            if target != nil, settings[id] == nil {
                var setting = JournalBehaviourSetting(id: id, active: !item.hidden, updatedTs: now)
                if let name = item.displayName { setting.nameOverride = name }
                settings[id] = setting
            }
            for alias in item.aliases where JournalWordingTable.target(for: alias) != JournalWordingTarget(id, qualifier) {
                decisions.append(.init(wordingNorm: JournalRead.normalize(alias), wording: alias, behaviourId: id,
                                       qualifier: qualifier?.rawValue, origin: .adopted, decidedTs: now))
            }
        }
        return (decisions, settings.values.sorted { $0.id < $1.id })
    }

    /// Events for the old caffeine log. Hand-logged intakes become the wearer's; Apple Health intakes keep
    /// their sample id, so the Health sync recognises them instead of adding them again.
    public static func caffeineEvents(_ intakes: [LegacyCaffeineIntake], now: Int) -> [JournalEvent] {
        intakes.map { intake in
            let ts = Int(intake.at.timeIntervalSince1970)
            let fromHealth = intake.externalId != nil
            return JournalEvent(id: "adopted-caffeine-" + intake.id, behaviourId: "caffeine",
                                day: JournalObservations.day(forTimestamp: ts, mainSleepOnset: nil), ts: ts,
                                amount: intake.mg, unit: intake.mg == nil ? nil : JournalUnit.mg.rawValue,
                                source: fromHealth ? JournalEvent.Source.appleHealth : JournalEvent.Source.adopted,
                                externalId: intake.externalId ?? "legacy-caffeine:" + intake.id,
                                createdTs: now, updatedTs: now)
        }
    }

    /// Events for the mood check-in (1 to 5) and the dose rows.
    public static func seriesEvents(mood: [MetricPoint], alcoholDoses: [MetricPoint], caffeineDoses: [MetricPoint],
                                    now: Int) -> [JournalEvent] {
        var out: [JournalEvent] = []
        for point in mood {
            let scale = min(5, max(1, Int(point.value.rounded())))
            out.append(JournalEvent(id: "adopted-mood-" + point.day, behaviourId: "mood", day: point.day, scale: scale,
                                    source: JournalEvent.Source.adopted, externalId: "legacy-mood:" + point.day,
                                    createdTs: now, updatedTs: now))
        }
        for point in alcoholDoses {
            let drinks = max(0, point.value)
            out.append(JournalEvent(id: "adopted-alcohol-" + point.day, behaviourId: "alcohol", day: point.day,
                                    amount: drinks > 0 ? drinks : nil,
                                    unit: drinks > 0 ? JournalUnit.drinks.rawValue : nil, answer: drinks > 0,
                                    source: JournalEvent.Source.adopted, externalId: "legacy-dose-alcohol:" + point.day,
                                    createdTs: now, updatedTs: now))
        }
        for point in caffeineDoses {
            out.append(JournalEvent(id: "adopted-caffeine-late-" + point.day, behaviourId: "caffeine_late", day: point.day,
                                    answer: Int(point.value.rounded()) >= lateCaffeineBucket,
                                    source: JournalEvent.Source.adopted,
                                    externalId: "legacy-dose-caffeine:" + point.day, createdTs: now, updatedTs: now))
        }
        return out
    }

    /// Catalogue behaviours answered within the lookback, to be asked from now on. A behaviour the wearer
    /// already has a setting for keeps it.
    public static func activeFromHistory(_ observations: [JournalObservation], existing: Set<String>, now: Int)
        -> [JournalBehaviourSetting] {
        let ids = Set(observations.compactMap { obs -> String? in
            guard obs.provenance != .derived, obs.provenance != .measured,
                  let def = JournalBehaviourCatalog.behaviour(obs.behaviourId), def.kind != .derived else { return nil }
            return def.id
        })
        return ids.subtracting(existing).sorted().map { JournalBehaviourSetting(id: $0, active: true, updatedTs: now) }
    }

    // MARK: - Run

    /// Runs the adoption once. The app passes the two stores it keeps in preferences; the store-held ones
    /// are read here. Safe to call on every launch: after the first run it returns at once.
    @discardableResult
    public static func run(reader: StoreReader, catalog: [LegacyCatalogItem], caffeine: [LegacyCaffeineIntake],
                           now: Date = Date()) async throws -> Report {
        let store = reader.store
        var report = Report()
        if try await store.cursor(cursor) != nil {
            report.skipped = true
            return report
        }
        let nowTs = Int(now.timeIntervalSince1970)
        let today = StoreReader.localDayKey(now)
        let first = "0000-01-01"

        let plan = catalogPlan(catalog, now: nowTs)
        report.decisions = try await store.insertMissingJournalWordingDecisions(plan.decisions)
        let existingSettings = Set(try await store.journalBehaviourSettings().map(\.id))
        let newSettings = plan.settings.filter { !existingSettings.contains($0.id) }
        try await store.upsertJournalBehaviourSettings(newSettings)

        let mood = try await store.metricSeries(deviceId: moodSource, key: moodKey, from: first, to: today)
        let alcohol = try await store.metricSeries(deviceId: doseSource, key: alcoholDoseKey, from: first, to: today)
        let lateCaffeine = try await store.metricSeries(deviceId: doseSource, key: caffeineDoseKey, from: first, to: today)
        let events = caffeineEvents(caffeine, now: nowTs)
            + seriesEvents(mood: mood, alcoholDoses: alcohol, caffeineDoses: lateCaffeine, now: nowTs)
        try await store.upsertJournalEvents(events)
        report.events = events.count

        let since = Calendar(identifier: .gregorian).date(byAdding: .day, value: -activeLookbackDays, to: now) ?? now
        let observations = await JournalObservations.read(reader: reader, from: StoreReader.localDayKey(since), to: today)
        let active = activeFromHistory(observations, existing: existingSettings.union(newSettings.map(\.id)), now: nowTs)
        try await store.upsertJournalBehaviourSettings(active)
        report.settings = newSettings.count + active.count

        try await store.setCursor(cursor, nowTs)
        return report
    }
}
