import Foundation
import StrandAnalytics
import WhoopStore

// JournalSuggestions.swift — what to add to the journal (journal round two, decisions 2026-12-07, items 12 to 14).
//
// Only catalogue entries are ever suggested, at most two at a time and at most once a week. A wearer with more than
// `JournalInsights.manyQuestionsAbove` daily questions gets each one as a swap for the entry that shows least.
//
// - With the coach on, the cheap model picks from the candidates with one sentence why, from the mornings nothing
//   explains, the wearer's goals, what they said in the chat, the food log and the workouts. The prompt and the
//   checks live here, so both apps send the same instructions and accept only what the same checks let through.
// - Without the coach, the computed fallback offers the best-evidenced entries the wearer does not track, and only
//   when enough weak mornings stay unexplained.
//
// Medication, mind, cycle and substances (`onlyWhenMentioned`) are never suggested from data: the coach may offer
// one only when the wearer brought it up in the chat, and the computed fallback leaves them out entirely.
//
// Analysis migration required: no. A suggestion changes nothing until the wearer turns an entry on.

public enum JournalSuggestions {

    /// At most this many suggestions at a time.
    public static let shownAtOnce = 2
    /// At most one new set per this many days.
    public static let everyDays = 7
    /// The weak mornings, in the last `lookbackDays`, that nothing tracked explains before anything is suggested.
    public static let unexplainedNeeded = 4
    public static let lookbackDays = 30
    /// A morning in the lowest quarter of the wearer's own recent mornings is a weak one.
    public static let weakShare = 0.25
    /// Fewer mornings than this and nothing counts as weak.
    public static let minimumMornings = 14

    static let lastSetCursor = "journal.suggestions.lastTs"

    /// Categories suggested only after the wearer mentioned them in the chat, never from data.
    public static let onlyWhenMentioned: Set<JournalBehaviourCategory> = [.medication, .mind, .cycle, .other]

    /// The catalogue entries by strength of evidence (docs/fork/research/journal-catalogue.md): wearable data and
    /// reviews first, then trials, instrument items, felt scales, laboratory and observational work. Entries in
    /// `onlyWhenMentioned` categories are not listed.
    public static let evidenceOrder: [String] = [
        "alcohol", "caffeine", "sick", "screen_in_bed", "outdoors", "travel",
        "sleep_quality_felt", "muscle_soreness", "tiredness",
        "bedroom_warm", "noisy_night", "warm_bath", "strength_training", "pain", "high_altitude", "night_shift",
        "vaccination", "jet_lag", "magnesium",
        "read_in_bed", "nap", "busy_late",
        "bright_light_evening", "light_while_sleeping", "morning_light", "shared_bed", "pet_in_bed",
        "slept_elsewhere", "day_off", "allergy_symptoms", "massage", "todo_list", "earplugs", "sleep_mask",
        "fatty_fish", "glycine", "l_theanine", "valerian", "melatonin", "iron",
    ]

    /// One suggestion: turn `behaviourId` on, or swap it for `swapFor`.
    public struct Suggestion: Codable, Equatable, Sendable {
        public var behaviourId: String
        public var swapFor: String?
        /// The coach's sentence in the app language; nil for a computed one (the screen says why in its own words).
        public var reason: String?
        public var byCoach: Bool

        public init(behaviourId: String, swapFor: String? = nil, reason: String? = nil, byCoach: Bool) {
            self.behaviourId = behaviourId
            self.swapFor = swapFor
            self.reason = reason
            self.byCoach = byCoach
        }
    }

    // MARK: - Candidates

    /// What may be suggested: catalogue entries that are not derived, not in the day check, not asked and never
    /// decided by the wearer (a row in the settings means they chose, so a declined suggestion stays declined).
    /// An entry of an `onlyWhenMentioned` category, or one of `JournalBehaviourCatalog.coachPrivateIds`, only
    /// when its id is in `mentioned`.
    public static func candidates(settings: [JournalBehaviourSetting], asked: Set<String>,
                                  mentioned: Set<String> = []) -> [String] {
        let decided = Set(settings.map(\.id))
        return JournalBehaviourCatalog.all.compactMap { def -> String? in
            guard def.kind != .derived, !JournalBehaviourCatalog.dayCheck.contains(def.id),
                  !asked.contains(def.id), !decided.contains(def.id) else { return nil }
            let sensitive = onlyWhenMentioned.contains(def.category) || JournalBehaviourCatalog.coachPrivateIds.contains(def.id)
            if sensitive && !mentioned.contains(def.id) { return nil }
            return def.id
        }
    }

    /// The entries the wearer named in their own chat messages, by an entry's name in any app language as a whole
    /// phrase ("I started taking melatonin"). Only these open the sensitive categories to the coach.
    public static func mentioned(in messages: [String]) -> Set<String> {
        let texts = messages.map { " " + JournalBehaviourNames.fold($0) + " " }
        var out = Set<String>()
        for (id, names) in JournalBehaviourNames.behaviours {
            for name in names where !name.isEmpty {
                let folded = JournalBehaviourNames.fold(name)
                // Chinese names are written without spaces around them, so only alphabetic names need a boundary.
                let alphabetic = folded.unicodeScalars.allSatisfy { $0.value < 0x2E80 }
                guard !alphabetic || folded.count >= 3 else { continue }
                if texts.contains(where: { text in
                    guard let range = text.range(of: folded) else { return false }
                    guard alphabetic else { return true }
                    let before = text[text.index(before: range.lowerBound)]
                    let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
                    return !before.isLetter && !after.isLetter
                }) {
                    out.insert(id)
                    break
                }
            }
        }
        return out
    }

    // MARK: - Unexplained mornings

    /// The weak mornings in `from`...`to` that nothing tracked explains: a morning in the lowest `weakShare` of the
    /// wearer's mornings in that window is explained when, `lag` days before it, an entry with a shown harmful
    /// effect on that outcome was a yes, or when the wearer was sick, travelling, jet-lagged or vaccinated that day
    /// or the day before.
    public static func unexplainedMornings(outcome: [String: Double], observations: [JournalObservation],
                                           effects: [BehaviourEffectRow], outcomeKey: String = "recovery",
                                           from: String, to: String) -> [String] {
        let window = outcome.filter { $0.key >= from && $0.key <= to }
        guard window.count >= minimumMornings else { return [] }
        let sorted = window.values.sorted()
        let cut = sorted[max(0, Int(Double(sorted.count) * weakShare) - 1)]
        let weak = window.filter { $0.value <= cut }.map(\.key)

        var yes: [String: Set<String>] = [:]
        for o in observations where o.answer == true { yes[o.day, default: []].insert(o.behaviourId) }
        let harmful = effects.filter {
            $0.outcome == outcomeKey && $0.kind == "occurrence" && $0.shown && (($0.adjustedDelta ?? $0.delta) ?? 0) < 0
        }
        let excluded: Set<String> = ["sick", "travel", "jet_lag", "vaccination"]
        return weak.filter { day in
            let before = WeeklyDigestEngine.addDays(day, -1)
            if !(yes[day] ?? []).isDisjoint(with: excluded) || !(yes[before] ?? []).isDisjoint(with: excluded) {
                return false
            }
            return !harmful.contains { row in
                (yes[WeeklyDigestEngine.addDays(day, -row.lag)] ?? []).contains(row.behaviourId)
            }
        }.sorted()
    }

    // MARK: - Computed fallback

    /// The computed suggestions: the best-evidenced candidates outside the sensitive categories, only with at
    /// least `unexplainedNeeded` unexplained weak mornings. Above `manyQuestionsAbove` questions each one comes
    /// as a swap for the entry that shows least (`leastDifference`, most expendable first).
    public static func computed(candidates: [String], unexplained: Int, dailyQuestionCount: Int,
                                leastDifference: [String]) -> [Suggestion] {
        guard unexplained >= unexplainedNeeded else { return [] }
        let open = Set(candidates)
        let picks = evidenceOrder.filter { id in
            guard open.contains(id), let def = JournalBehaviourCatalog.behaviour(id) else { return false }
            return !onlyWhenMentioned.contains(def.category) && !JournalBehaviourCatalog.coachPrivateIds.contains(id)
        }.prefix(shownAtOnce)
        return withSwaps(picks.map { Suggestion(behaviourId: $0, byCoach: false) },
                         dailyQuestionCount: dailyQuestionCount, leastDifference: leastDifference)
    }

    static func withSwaps(_ suggestions: [Suggestion], dailyQuestionCount: Int, leastDifference: [String]) -> [Suggestion] {
        guard dailyQuestionCount > JournalInsights.manyQuestionsAbove else { return suggestions }
        var spare = leastDifference.filter { !JournalBehaviourCatalog.dayCheck.contains($0) }
        return suggestions.map { s in
            var s = s
            if s.swapFor == nil, !spare.isEmpty { s.swapFor = spare.removeFirst() }
            return s
        }
    }

    // MARK: - Weekly gate

    /// Whether a new set is due: never shown, or shown at least `everyDays` ago.
    public static func due(lastTs: Int?, now: Date) -> Bool {
        guard let lastTs else { return true }
        return Int(now.timeIntervalSince1970) - lastTs >= everyDays * 86_400
    }

    public static func lastSetTs(store: WhoopStore) async -> Int? { try? await store.cursor(lastSetCursor) }

    /// Records that a new set was made now, so the next one waits a week.
    public static func markSet(store: WhoopStore, now: Date = Date()) async throws {
        try await store.setCursor(lastSetCursor, Int(now.timeIntervalSince1970))
    }

    /// The wearer turned a suggestion down: the entry gets a setting that keeps it off, so it is not offered again.
    public static func decline(store: WhoopStore, behaviourId: String, now: Date = Date()) async throws {
        try await JournalBook.updateSetting(store: store, id: behaviourId, now: now) { $0.active = false }
    }

    /// The wearer took a suggestion: the entry is asked from now on, and a swapped one is no longer.
    public static func accept(store: WhoopStore, _ suggestion: Suggestion, now: Date = Date()) async throws {
        try await JournalBook.updateSetting(store: store, id: suggestion.behaviourId, now: now) {
            $0.active = true
            $0.archived = false
        }
        if let old = suggestion.swapFor {
            try await JournalBook.updateSetting(store: store, id: old, now: now) { $0.active = false }
        }
    }

    // MARK: - Reading the store

    /// The inputs both the computed set and the coach prompt need, read once.
    public struct Context: Sendable {
        public var candidates: [String]
        public var unexplained: [String]
        public var dailyQuestionCount: Int
        public var asked: [String]
        public var leastDifference: [String]
        /// What the food log and the workouts recorded in the window, as short English lines.
        public var foodLog: [String] = []
        public var workouts: [String] = []
    }

    /// The food log's and the workouts' yes days per entry in the window ("Late meal: 6 of 30 days"), most
    /// frequent first, so the coach can name a reason without seeing a single day or meal.
    public static func sourceSummary(_ observations: [JournalObservation], days: Int) -> (foodLog: [String], workouts: [String]) {
        func lines(_ source: String) -> [String] {
            var counts: [String: Int] = [:]
            for o in observations where o.answer == true && o.sources.contains(source) { counts[o.behaviourId, default: 0] += 1 }
            return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { id, n in
                "\(JournalBehaviourNames.name(id, languageTag: "en") ?? id): \(n) of \(days) days"
            }
        }
        return (lines(JournalEvent.Source.foodLog), lines(JournalEvent.Source.workouts))
    }

    /// Reads the context for `today`. `mentioned` are entry ids the wearer brought up in the chat (the app finds
    /// them; only they open the sensitive categories to the coach).
    public static func context(reader: StoreReader, today: String, languageTag: String,
                               mentioned: Set<String> = []) async -> Context {
        let page = await JournalBook.dayPage(reader: reader, day: today, today: today, languageTag: languageTag)
        let asked = page.entries.filter { $0.active && !$0.archived && !$0.derived }.map(\.id)
        let settings = (try? await reader.store.journalBehaviourSettings()) ?? []
        let from = WeeklyDigestEngine.addDays(today, -(lookbackDays - 1))
        let dailyRows = StoreReader.mergeDaily(imported: await reader.unionDailyMetrics(from: from, to: today),
                                               computed: await reader.unionComputedDailyMetrics(from: from, to: today))
        let series = await reader.exploreSeries(key: "recovery", source: "my-whoop", from: from, to: today,
                                                dailyRows: dailyRows, suppressedSleepWakeDays: [])
        let outcome = Dictionary(series.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        let observations = await JournalObservations.read(reader: reader, from: WeeklyDigestEngine.addDays(from, -2),
                                                          to: today)
        let effects = (try? await reader.store.behaviourEffects(window: "all")) ?? []
        let unexplained = unexplainedMornings(outcome: outcome, observations: observations, effects: effects,
                                              from: from, to: today)
        let questions = page.groups.flatMap(\.rows).count
        let summary = sourceSummary(observations.filter { $0.day >= from }, days: lookbackDays)
        return Context(candidates: candidates(settings: settings, asked: Set(asked), mentioned: mentioned),
                       unexplained: unexplained, dailyQuestionCount: questions, asked: asked,
                       leastDifference: JournalInsights.leastDifferenceFirst(page.groups.flatMap(\.rows).map(\.id),
                                                                             rows: effects),
                       foodLog: summary.foodLog, workouts: summary.workouts)
    }

    // MARK: - Coach

    /// The instruction for the cheap model. A line format, as for the tidy-up.
    public static let system = """
    You suggest at most two entries a person could add to their habit journal, so that their weak mornings get \
    explained. You get the candidates (id, English name, category, evidence), how many weak mornings nothing they \
    track explains, their goals, what they said in the chat, a summary of their food log and workouts, and the \
    entries they are asked now.

    Write at most two lines, and nothing else:
    ADD <candidate id> | <one short sentence why, in the app language>
    SWAP <candidate id> <asked id> | <one short sentence why, in the app language>

    Rules:
    - Only candidate ids. Never invent one.
    - SWAP only when the message says swaps are needed; then every line is a SWAP, and <asked id> is one of the \
    entries they are asked now that shows least (listed first).
    - The sentence names a concrete reason from what you were given (a goal, something said in the chat, late \
    meals in the food log, hard evening workouts). No diagnosis, no medical advice, no numbers you were not given.
    - Prefer entries with stronger evidence when reasons are equal.
    - Write nothing when no candidate has a concrete reason.
    """

    /// The user message. `goals` and `chatMentions` are short lines the app writes (goal titles, the names of the
    /// entries the wearer mentioned); the food log and workouts come as counts. Never answers or dates.
    public static func prompt(context: Context, goals: [String], chatMentions: [String], languageTag: String) -> String {
        var lines = ["App language: \(languageTag)",
                     "Weak mornings nothing tracked explains (last \(lookbackDays) days): \(context.unexplained.count)",
                     "Swaps needed: \(context.dailyQuestionCount > JournalInsights.manyQuestionsAbove ? "yes" : "no")",
                     "", "Candidates (id | English name | category | evidence):"]
        let rank = Dictionary(evidenceOrder.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        for id in context.candidates {
            guard let def = JournalBehaviourCatalog.behaviour(id) else { continue }
            let name = JournalBehaviourNames.name(id, languageTag: "en") ?? id
            let evidence = rank[id].map { $0 < 20 ? "strong" : "moderate" } ?? "weak"
            lines.append("\(id) | \(name) | \(def.category.rawValue) | \(evidence)")
        }
        lines.append("")
        lines.append("Asked now, least difference first:")
        let asked = Set(context.asked)
        for id in context.leastDifference where asked.contains(id) {
            lines.append("\(id) | \(JournalBehaviourNames.name(id, languageTag: "en") ?? id)")
        }
        func section(_ title: String, _ items: [String]) {
            lines.append("")
            lines.append(title + ":")
            lines += items.isEmpty ? ["(none)"] : items.map { "- " + $0 }
        }
        section("Goals", goals)
        section("Said in the chat", chatMentions)
        section("Food log", context.foodLog)
        section("Workouts", context.workouts)
        return lines.joined(separator: "\n")
    }

    /// The suggestions of one reply, checked: candidate ids only, a swap only for an asked entry, no entry twice,
    /// at most `shownAtOnce`. Without swaps needed a SWAP line counts as ADD; with swaps needed an ADD gets the
    /// least-difference entry not taken yet.
    public static func parse(_ raw: String, context: Context) -> [Suggestion] {
        let candidates = Set(context.candidates)
        let asked = Set(context.asked)
        let swaps = context.dailyQuestionCount > JournalInsights.manyQuestionsAbove
        var out: [Suggestion] = []
        for line in raw.split(whereSeparator: \.isNewline) {
            guard out.count < shownAtOnce else { break }
            let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let words = (parts.first ?? "").split(separator: " ").map(String.init)
            guard let verb = words.first?.uppercased(), words.count >= 2, candidates.contains(words[1]),
                  !out.contains(where: { $0.behaviourId == words[1] }) else { continue }
            let reason = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
            var swapFor: String?
            switch verb {
            case "ADD": break
            case "SWAP":
                guard words.count >= 3, asked.contains(words[2]), !out.contains(where: { $0.swapFor == words[2] })
                else { continue }
                swapFor = swaps ? words[2] : nil
            default: continue
            }
            out.append(Suggestion(behaviourId: words[1], swapFor: swapFor, reason: reason, byCoach: true))
        }
        guard swaps else { return out }
        let taken = Set(out.compactMap(\.swapFor))
        return withSwaps(out, dailyQuestionCount: context.dailyQuestionCount,
                         leastDifference: context.leastDifference.filter { asked.contains($0) && !taken.contains($0) })
    }
}
