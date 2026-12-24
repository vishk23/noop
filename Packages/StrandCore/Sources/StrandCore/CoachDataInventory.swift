import Foundation

// MARK: - "What do you know about me?"
//
// The coach's answer to which data it has and what it remembers, assembled on the device. The app reads
// each area only under the wearer's own data-access grant and hands this type plain values: names it wrote
// itself, generic source labels, day keys and counts. This type turns them into the one text block the model
// reads. It never sees a reading, an entry's text or an identifier, so it cannot leak one; the only free text
// it carries is the coach's own saved memory, which the caller passes only with the memory grant.

/// The coach's inventory of what it can and cannot see. Pure: every value comes in as an argument, so the
/// wording, the coverage arithmetic and the caps are pinned by tests without a store or an engine.
public enum CoachDataInventory {

    /// How far one area reaches: its first and last day, on how many days, and how many entries.
    public struct Coverage: Equatable, Sendable {
        public let firstDay: String
        public let lastDay: String
        /// Distinct calendar days with at least one entry; nil when only a total is known (several series merged).
        public let days: Int?
        public let entries: Int

        public init(firstDay: String, lastDay: String, days: Int?, entries: Int) {
            self.firstDay = firstDay
            self.lastDay = lastDay
            self.days = days
            self.entries = entries
        }

        /// The coverage of a list of `yyyy-MM-dd` day keys, one per entry. Malformed keys are skipped rather
        /// than allowed to become a first or last day; nil when no key is left.
        public static func of<S: Sequence>(dayKeys: S) -> Coverage? where S.Element == String {
            var entries = 0
            var distinct = Set<String>()
            for key in dayKeys where CoachDataInventory.isDayKey(key) {
                entries += 1
                distinct.insert(key)
            }
            guard let first = distinct.min(), let last = distinct.max() else { return nil }
            return Coverage(firstDay: first, lastDay: last, days: distinct.count, entries: entries)
        }

        /// Several coverages as one: the earliest first day, the latest last day and the summed entries. The
        /// distinct-day count of a merge is unknown (two series can share a day), so it is dropped unless there
        /// was only one part.
        public static func merging(_ parts: [Coverage]) -> Coverage? {
            guard let first = parts.map(\.firstDay).min(), let last = parts.map(\.lastDay).max() else { return nil }
            return Coverage(firstDay: first, lastDay: last, days: parts.count == 1 ? parts[0].days : nil,
                            entries: parts.reduce(0) { $0 + $1.entries })
        }
    }

    /// One kind of data the coach may read under the current grants.
    public struct Area: Equatable, Sendable {
        public let name: String
        /// The noun one entry is counted in, singular and plural ("night", "nights").
        public let noun: (String, String)
        public let coverage: Coverage?
        /// Generic source labels only (`CoachLocalSourceLabel` on the app side), never a device or file name.
        public let sources: [String]
        /// App-authored detail, for example "12 kinds of measurement" or "today's reading only".
        public let detail: String?
        /// The tools that read the actual values, already narrowed to the ones the wearer granted.
        public let readWith: [String]

        public init(name: String, noun: (String, String) = ("entry", "entries"), coverage: Coverage?,
                    sources: [String] = [], detail: String? = nil, readWith: [String] = []) {
            self.name = name
            self.noun = noun
            self.coverage = coverage
            self.sources = sources
            self.detail = detail
            self.readWith = readWith
        }

        public static func == (lhs: Area, rhs: Area) -> Bool {
            lhs.name == rhs.name && lhs.noun == rhs.noun && lhs.coverage == rhs.coverage
                && lhs.sources == rhs.sources && lhs.detail == rhs.detail && lhs.readWith == rhs.readWith
        }
    }

    /// Data NOOP keeps on the device that no coach tool reads, named so the coach can say so instead of guessing.
    public struct StoredOnly: Equatable, Sendable {
        public let name: String
        public let coverage: Coverage?
        public let noun: String

        public init(name: String, coverage: Coverage?, noun: String = "entries") {
            self.name = name
            self.coverage = coverage
            self.noun = noun
        }
    }

    /// One fact the coach saved about the wearer.
    public struct MemoryItem: Equatable, Sendable {
        public enum Status: String, Sendable { case confirmed, hypothesis, unconfirmed }
        public let category: String
        public let text: String
        public let pinned: Bool
        public let status: Status
        /// The `yyyy-MM-dd` day the fact was saved.
        public let savedDay: String

        public init(category: String, text: String, pinned: Bool, status: Status, savedDay: String) {
            self.category = category
            self.text = text
            self.pinned = pinned
            self.status = status
            self.savedDay = savedDay
        }
    }

    /// The coach's own memory: the facts in force, how many expired, and how many conversations are kept.
    public struct Memory: Equatable, Sendable {
        public let items: [MemoryItem]
        public let expired: Int
        public let conversations: Int

        public init(items: [MemoryItem], expired: Int, conversations: Int) {
            self.items = items
            self.expired = expired
            self.conversations = conversations
        }
    }

    /// The most saved facts the report lists; the rest are counted. Every fact in force fits for nearly every
    /// wearer, and the cap keeps a long memory from crowding out the answer.
    public static let memoryLimit = 40
    /// The longest a single fact is quoted, in characters. Facts are one sentence by design; this only stops an
    /// old, overlong one from carrying a paragraph.
    public static let factCharacterLimit = 220

    /// The inventory text the model reads.
    ///
    /// - Parameters:
    ///   - today: the local `yyyy-MM-dd` day, for "latest today / N days ago".
    ///   - areas: what the coach may read now, in the order to show.
    ///   - memory: the saved facts, or nil when the memory grant is off (the caller then lists memory in `withheld`).
    ///   - withheld: everyday names of the kinds of data the wearer has not shared with the coach.
    ///   - storedOnly: data kept on the device that no coach tool reads.
    public static func report(today: String, areas: [Area], memory: Memory?, withheld: [String],
                              storedOnly: [StoredOnly]) -> String {
        var lines = ["WHAT I KNOW ABOUT THE USER (local inventory on \(today); coverage and counts only, no readings):"]

        lines.append("")
        lines.append("DATA I CAN READ:")
        if areas.isEmpty {
            lines.append("  • Nothing: no kind of health data is shared with me right now.")
        }
        for area in areas { lines.append("  • " + areaLine(area, today: today)) }

        if let memory {
            lines.append("")
            lines.append(contentsOf: memoryLines(memory))
        }

        if !withheld.isEmpty {
            lines.append("")
            lines.append("NOT SHARED WITH ME (the user switched these off under Coach settings › Privacy & data › "
                         + "Data access; I cannot see whether any such data exists, and only the user can turn it on):")
            for name in withheld { lines.append("  • \(name)") }
        }

        let kept = storedOnly.filter { $0.coverage != nil }
        if !kept.isEmpty {
            lines.append("")
            lines.append("KEPT IN THE APP BUT NOT READABLE BY ME (I know they exist, not what they say):")
            for item in kept {
                guard let coverage = item.coverage else { continue }
                lines.append("  • \(item.name): \(countPhrase(coverage, noun: (item.noun, item.noun))), "
                             + "\(spanPhrase(coverage, today: today))")
            }
        }

        lines.append("")
        lines.append("HOW TO ANSWER: describe these areas in plain words, with how far back each goes and how recent it is. "
                     + "An area marked 'nothing stored yet' has no data; say so rather than guessing. Never claim data "
                     + "that is not listed here. To quote actual values, call the read tool named on the area's line.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Lines

    static func areaLine(_ area: Area, today: String) -> String {
        var parts: [String] = []
        if let coverage = area.coverage {
            parts.append("\(countPhrase(coverage, noun: area.noun)), \(spanPhrase(coverage, today: today))")
        } else if area.detail == nil {
            parts.append("nothing stored yet")
        }
        if let detail = area.detail { parts.append(detail) }
        if !area.sources.isEmpty { parts.append("sources: " + area.sources.joined(separator: ", ")) }
        if !area.readWith.isEmpty { parts.append("read with " + area.readWith.joined(separator: ", ")) }
        return "\(area.name): " + parts.joined(separator: "; ")
    }

    static func countPhrase(_ coverage: Coverage, noun: (String, String)) -> String {
        let word = coverage.entries == 1 ? noun.0 : noun.1
        guard let days = coverage.days, days != coverage.entries else { return "\(coverage.entries) \(word)" }
        return "\(coverage.entries) \(word) on \(days) \(days == 1 ? "day" : "days")"
    }

    static func spanPhrase(_ coverage: Coverage, today: String) -> String {
        let span = coverage.firstDay == coverage.lastDay
            ? "on \(coverage.firstDay)"
            : "\(coverage.firstDay) to \(coverage.lastDay)"
        guard let ago = daysBetween(coverage.lastDay, today) else { return span }
        switch ago {
        case ..<0: return span
        case 0: return span + " (latest today)"
        case 1: return span + " (latest yesterday)"
        default: return span + " (latest \(ago) days ago)"
        }
    }

    static func memoryLines(_ memory: Memory) -> [String] {
        var lines = ["MY SAVED MEMORY ABOUT THE USER (\(memory.items.count) \(memory.items.count == 1 ? "fact" : "facts") in force):"]
        if memory.items.isEmpty { lines.append("  • No facts saved yet.") }
        let ordered = memory.items.enumerated().sorted { left, right in
            if left.element.pinned != right.element.pinned { return left.element.pinned }
            if left.element.savedDay != right.element.savedDay { return left.element.savedDay > right.element.savedDay }
            return left.offset < right.offset
        }.map(\.element)
        for item in ordered.prefix(memoryLimit) {
            var tags = [item.category]
            if item.pinned { tags.append("pinned") }
            switch item.status {
            case .confirmed: break
            case .hypothesis: tags.append("hypothesis")
            case .unconfirmed: tags.append("unconfirmed, ask before relying on it")
            }
            tags.append("saved \(item.savedDay)")
            lines.append("  • [\(tags.joined(separator: ", "))] \(oneLine(item.text))")
        }
        if ordered.count > memoryLimit {
            lines.append("  • \(ordered.count - memoryLimit) more facts are saved; ask about a topic to bring the matching ones up.")
        }
        var tail: [String] = []
        if memory.expired > 0 {
            tail.append("\(memory.expired) expired \(memory.expired == 1 ? "fact is" : "facts are") kept but no longer used")
        }
        tail.append("\(memory.conversations) past \(memory.conversations == 1 ? "conversation is" : "conversations are") stored "
                    + "(search_past_conversations reads them)")
        lines.append("  " + tail.joined(separator: "; ") + ".")
        return lines
    }

    /// A fact as one trimmed line, cut at `factCharacterLimit` on a word boundary.
    static func oneLine(_ text: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard flat.count > factCharacterLimit else { return flat }
        let cut = flat.prefix(factCharacterLimit)
        let trimmed = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return String(trimmed) + " …"
    }

    // MARK: - Day keys

    static func isDayKey(_ key: String) -> Bool {
        key.count == 10 && key.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Whole calendar days from `from` to `to`, both `yyyy-MM-dd`; nil for a malformed key.
    static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard isDayKey(from), isDayKey(to), let a = dayFormatter.date(from: from), let b = dayFormatter.date(from: to)
        else { return nil }
        return Int((b.timeIntervalSince(a) / 86_400).rounded())
    }

    /// The local `yyyy-MM-dd` key of a Unix timestamp, for callers that hold timestamps rather than day keys.
    public static func dayKey(_ ts: Int, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    // MARK: - The question

    /// Whether a question asks what the coach knows about the wearer or which data it has. English and German,
    /// like the rest of the local routing; other languages reach the same decision through the cheap model's
    /// `data_catalog` flag. Deliberately phrase-based: "what do you know about HRV?" asks for knowledge, not for
    /// an inventory, and must not open one.
    public static func asksWhatCoachKnows(_ question: String) -> Bool {
        let text = question
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "’", with: "'")
        // A keyboard without umlauts writes "ueber" and "fuer"; the phrases below hold the folded "uber" and "fur".
        let flat = text.split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map { $0 == "ueber" ? "uber" : $0 == "fuer" ? "fur" : String($0) }
            .joined(separator: " ")
        let phrases = [
            // English
            "what do you know about me", "what you know about me", "what else do you know about me",
            "what do you remember about me", "what have you saved about me", "what have you stored about me",
            "what data do you have", "which data do you have", "what data have you got",
            "what information do you have", "which information do you have", "what info do you have",
            "what can you see about me", "what can you see of my", "what data can you see", "which data can you see",
            "what do you have access to", "what data do you have access to", "what can you access",
            "what do you have on me", "what data of mine", "which of my data",
            // German
            "was weisst du uber mich", "was weisst du alles uber mich", "was weisst du von mir",
            "was hast du uber mich gespeichert", "was hast du dir uber mich gemerkt", "was merkst du dir uber mich",
            "welche daten hast du", "welche daten kennst du", "welche daten siehst du", "welche daten von mir",
            "welche meiner daten", "welche informationen hast du", "was siehst du von mir", "was kannst du sehen",
            "worauf hast du zugriff", "auf welche daten hast du zugriff", "was hast du fur daten",
        ]
        // Whole words only: padded with spaces, "about me" cannot match the start of "about melatonin" nor
        // "on me" of "on metformin".
        let padded = " " + flat + " "
        return phrases.contains { padded.contains(" " + $0 + " ") }
    }
}
