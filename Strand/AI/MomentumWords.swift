import Foundation
import StrandAnalytics

/// The coach's own words for the Momentum rows (owner 2026-11-28: "Coach schreibt Texte").
///
/// Once a day, after the feed has been worked out, the coach rewords the rows in its own voice. Every screen still
/// gets the feed from `MomentumResolver.feed`, which lays the coach's words over the rows they were written for and
/// keeps the device's template wherever there are none: the coach off, the call failed, or the row has changed
/// since. "Changed" is exact: words are kept with the template text they were written from (`source`), and a row
/// whose template reads differently now (fewer sessions owed, a new milestone) shows the template again. The words
/// can never carry a figure the template did not: each is filtered against it (`ForgeNoteFigures.filter`).
///
/// Rows whose words belong elsewhere or change by the hour stay templates: the health warning speaks in its banner's
/// words, the strap battery and the step counts move through the day, a status or calibration line is the app's.
///
/// Analysis migration required: no. Presentation of the feed only; the ranking and every stored value are untouched.
enum MomentumWords {

    /// One row's words, with the template text they were written from.
    struct Words: Codable, Equatable {
        var kind: String
        var source: String
        var headline: String
        var detail: String
    }

    /// One row as the coach is given it.
    struct Template: Codable, Equatable {
        var kind: String
        var headline: String
        var detail: String
        var actionLine: String?
        var deltaText: String?

        var source: String { MomentumWords.fingerprint(headline: headline, detail: detail) }
        /// Every figure the row shows, which is all the coach's words may name.
        var figures: String { [headline, detail, actionLine ?? "", deltaText ?? ""].joined(separator: "\n") }
    }

    private struct Stored<T: Codable>: Codable {
        var day: String
        var items: [T]
    }

    static let wordsKey = "noop.momentum.coachWords"
    static let templatesKey = "noop.momentum.templates"
    /// How many times wording was tried today, so a provider that keeps failing is not called on every load.
    static let attemptsKey = "noop.momentum.coachWords.attempts"
    static let maxAttemptsPerDay = 3

    /// The kinds the coach rewords.
    static let wordedKinds: Set<MomentumKind> = [
        .planDeviation, .weeklyTrainingGoal, .milestone, .weightMilestone, .restDayNeeded, .recoveryRead,
        .trainingSuggestion, .sleepCatchUp, .streak, .hrvTrend, .bedtimeTarget, .cyclePhase,
    ]
    // Not `goalCheckIn`: it often asks or suggests ("A sleep goal?"), and on 2026-11-28 the coach turned that offer
    // into "Your sleep goal is going well", a goal that did not exist.

    /// Whether a row of `kind` may be kept for the coach and sent to its provider. The cycle phase only with the
    /// separate consent and everything the phase reading itself needs (`CycleAwarenessPrefs.coachMayReadPhase`,
    /// phase 3 Q55): the cloud coach never reads the phase through its own rewording of a row.
    static func mayWord(_ kind: MomentumKind, defaults: UserDefaults = .standard) -> Bool {
        guard wordedKinds.contains(kind) else { return false }
        return kind != .cyclePhase || CycleAwarenessPrefs.coachMayReadPhase(defaults)
    }

    static func fingerprint(headline: String, detail: String) -> String { headline + "\n" + detail }

    // MARK: - The feed's side

    /// The feed with the coach's words laid over the rows they were written for, after noting today's rows for
    /// the coach to word. Called by `MomentumResolver.feed`, the one funnel every screen reads.
    static func applying(_ messages: [MomentumMessage], day: String,
                         defaults: UserDefaults = .standard) -> [MomentumMessage] {
        record(messages, day: day, defaults: defaults)
        let words = load(Words.self, wordsKey, day: day, defaults: defaults)
        guard !words.isEmpty else { return messages }
        return messages.map { m in
            guard wordedKinds.contains(m.kind),
                  let w = words.first(where: {
                      $0.kind == m.kind.rawValue && $0.source == fingerprint(headline: m.headline, detail: m.detail)
                  }) else { return m }
            return MomentumMessage(kind: m.kind, tone: m.tone, headline: w.headline,
                                   detail: w.detail.isEmpty ? m.detail : w.detail, actionLine: m.actionLine,
                                   progress: m.progress, deltaText: m.deltaText, action: m.action)
        }
    }

    /// The template headline behind a row as shown, so something keyed on the headline (a goal notice on the
    /// timeline) stays the same thing when the coach's words arrive later in the day.
    static func templateHeadline(_ m: MomentumMessage, day: String, defaults: UserDefaults = .standard) -> String {
        guard let w = load(Words.self, wordsKey, day: day, defaults: defaults)
            .first(where: { $0.kind == m.kind.rawValue && $0.headline == m.headline }) else { return m.headline }
        return w.source.components(separatedBy: "\n").first ?? m.headline
    }

    /// Today's rows the coach may word, newest reading per kind.
    static func record(_ messages: [MomentumMessage], day: String, defaults: UserDefaults = .standard) {
        var current = load(Template.self, templatesKey, day: day, defaults: defaults)
        var changed = false
        for m in messages where mayWord(m.kind, defaults: defaults) {
            let t = Template(kind: m.kind.rawValue, headline: m.headline, detail: m.detail,
                             actionLine: m.actionLine, deltaText: m.deltaText)
            if let i = current.firstIndex(where: { $0.kind == t.kind }) {
                if current[i] != t { current[i] = t; changed = true }
            } else {
                current.append(t); changed = true
            }
        }
        if changed { save(current, templatesKey, day: day, defaults: defaults) }
    }

    /// The rows still without words today, or empty when there is nothing to do or the day's attempts are used.
    static func pending(day: String, defaults: UserDefaults = .standard) -> [Template] {
        let attempts = load(Int.self, attemptsKey, day: day, defaults: defaults).first ?? 0
        guard attempts < maxAttemptsPerDay else { return [] }
        let words = load(Words.self, wordsKey, day: day, defaults: defaults)
        // Checked again here: a row kept before the consent was withdrawn is never sent after it.
        return load(Template.self, templatesKey, day: day, defaults: defaults).filter { t in
            MomentumKind(rawValue: t.kind).map { mayWord($0, defaults: defaults) } ?? false
                && !words.contains { $0.kind == t.kind && $0.source == t.source }
        }
    }

    static func noteAttempt(day: String, defaults: UserDefaults = .standard) {
        let attempts = load(Int.self, attemptsKey, day: day, defaults: defaults).first ?? 0
        save([attempts + 1], attemptsKey, day: day, defaults: defaults)
    }

    /// Keeps `new` beside today's other words, replacing older words for the same kind.
    static func store(_ new: [Words], day: String, defaults: UserDefaults = .standard) {
        var words = load(Words.self, wordsKey, day: day, defaults: defaults)
        for w in new {
            words.removeAll { $0.kind == w.kind }
            words.append(w)
        }
        save(words, wordsKey, day: day, defaults: defaults)
    }

    // MARK: - The coach's side

    /// The instruction for one wording call: every row with its figures, what the coach already said today so the
    /// rows agree with the morning note, and the reply format.
    static func instruction(_ templates: [Template], saidToday: [String]) -> String {
        let rows = templates.map { t in
            var line = "\(t.kind) :: \(t.headline) :: \(t.detail)"
            if let a = t.actionLine, !a.isEmpty { line += " (suggested: \(a))" }
            if let d = t.deltaText, !d.isEmpty { line += " (shown beside it: \(d))" }
            return line
        }.joined(separator: "\n")
        let said = saidToday.isEmpty ? "" : """

        This morning you already told the person: \(saidToday.joined(separator: " ")) Keep the rows in line with that.
        """
        return """
        These are the rows of the person's Momentum page today, as the app words them: kind :: headline :: detail.
        \(rows)
        \(said)
        Write each row again in your own voice, as a coach who knows this person would say it: same meaning, same \
        direction, nothing added. The headline at most eight words, the detail one sentence of at most 22 words. \
        Keep every figure exactly as the row has it and add none. No greeting, no dashes, no bold, no emoji.
        Reply with one line per row in exactly this form and nothing else: kind :: headline :: detail
        Leave a row out if you cannot say it better.
        """
    }

    /// The words in a reply, each filtered against its row's own figures. A row whose headline would lose a figure
    /// it did not read is dropped whole.
    static func parse(_ reply: String, templates: [Template], effortOutOf100: Bool) -> [Words] {
        var out: [Words] = []
        for raw in reply.components(separatedBy: "\n") {
            let parts = raw.components(separatedBy: "::").map {
                $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*_-•")))
            }
            guard parts.count >= 2, let t = templates.first(where: { $0.kind == parts[0] }),
                  !out.contains(where: { $0.kind == t.kind }) else { continue }
            let headline = parts[1]
            let detail = parts.count > 2 ? parts[2...].joined(separator: " ") : ""
            let checkedHeadline = ForgeNoteFigures.filter(headline, sources: [t.figures], effortOutOf100: effortOutOf100)
            guard checkedHeadline.struck == 0, !headline.isEmpty else { continue }
            let checkedDetail = ForgeNoteFigures.filter(detail, sources: [t.figures], effortOutOf100: effortOutOf100)
            out.append(Words(kind: t.kind, source: t.source, headline: headline, detail: checkedDetail.text))
        }
        return out
    }

    // MARK: - Storage

    private static func load<T: Codable>(_ type: T.Type, _ key: String, day: String,
                                         defaults: UserDefaults) -> [T] {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Stored<T>.self, from: data),
              stored.day == day else { return [] }
        return stored.items
    }

    private static func save<T: Codable>(_ items: [T], _ key: String, day: String, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(Stored(day: day, items: items)) {
            defaults.set(data, forKey: key)
        }
    }
}
