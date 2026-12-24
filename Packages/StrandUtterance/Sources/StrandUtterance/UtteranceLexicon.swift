import Foundation

/// The merged, folded word tables of every language the reader uses for one locale. Built once per
/// primary language; the primary language's tables come first, so its number words win a clash.
struct UtteranceLexicon: Sendable {
    var numberWords: [String: Double] = [:]
    var scales: [String: Double] = [:]
    var halves: Set<String> = []
    var articles: Set<String> = []
    var compoundNumbers = false
    var connectors: Set<String> = []
    var decimalWords: Set<String> = []
    var separators: Set<String> = []
    var negations: Set<String> = []
    var yesWords: Set<String> = []
    var noWords: Set<String> = []
    var volumeUnits: [String: Double] = [:]
    var containers: [String: Double] = [:]
    var sizeWords: Set<String> = []
    var waterWords: [[String]] = []
    var caffeineWords: Set<String> = []
    var coffeeWords: Set<String> = []
    var milligramUnits: Set<String> = []
    var weightUnits: [String: Double] = [:]
    var weighWords: [[String]] = []
    var moodCues: [[String]] = []
    var moodWords: [(phrase: [String], value: Int)] = []
    var setConnectors: [[String]] = []
    var repWords: Set<String> = []
    var loadPrepositions: Set<String> = []
    var bodyweightWords: [[String]] = []
    var timeUnits: [String: Double] = [:]
    var restWords: Set<String> = []
    var linkWords: Set<String> = []
    var fillers: Set<String> = []
    var journalConcepts: [(triggers: [[String]], synonyms: [String])] = []
    var statusSynonyms: [String: [String]] = [:]
    var drinkTranslations: [(english: String, local: String)] = []
    var questionOpenings: [[String]] = []

    init(languages: [UtteranceLanguage]) {
        let f = UtteranceText.fold
        func words(_ s: String) -> [String] { f(s).split(separator: " ").map(String.init) }
        func set(_ s: Set<String>) -> Set<String> { Set(s.map(f)) }
        func merge<V>(_ into: inout [String: V], _ from: [String: V]) {
            for (k, v) in from where into[f(k)] == nil { into[f(k)] = v }
        }
        var concepts: [String: (triggers: [[String]], synonyms: [String])] = [:]
        var conceptOrder: [String] = []
        for l in languages {
            merge(&numberWords, l.numberWords)
            merge(&scales, l.scales)
            halves.formUnion(set(l.halves))
            articles.formUnion(set(l.articles))
            compoundNumbers = compoundNumbers || l.compoundNumbers
            connectors.formUnion(set(l.connectors))
            decimalWords.formUnion(set(l.decimalWords))
            separators.formUnion(set(l.separators))
            negations.formUnion(set(l.negations))
            yesWords.formUnion(set(l.yesWords))
            noWords.formUnion(set(l.noWords))
            merge(&volumeUnits, l.volumeUnits)
            merge(&containers, l.containers)
            sizeWords.formUnion(set(l.sizeWords))
            waterWords += l.waterWords.sorted().map(words)
            caffeineWords.formUnion(set(l.caffeineWords))
            coffeeWords.formUnion(set(l.coffeeWords))
            milligramUnits.formUnion(set(l.milligramUnits))
            merge(&weightUnits, l.weightUnits)
            weighWords += l.weighWords.sorted().map(words)
            moodCues += l.moodCues.sorted().map(words)
            moodWords += l.moodWords.sorted { $0.key < $1.key }.map { (words($0.key), $0.value) }
            setConnectors += l.setConnectors.sorted().map(words)
            repWords.formUnion(set(l.repWords))
            loadPrepositions.formUnion(set(l.loadPrepositions))
            bodyweightWords += l.bodyweightWords.sorted().map(words)
            merge(&timeUnits, l.timeUnits)
            restWords.formUnion(set(l.restWords))
            linkWords.formUnion(set(l.linkWords))
            fillers.formUnion(set(l.fillers))
            for key in l.journalConcepts.keys.sorted() {
                let c = l.journalConcepts[key]!
                if concepts[key] == nil { conceptOrder.append(key) }
                var cur = concepts[key] ?? ([], [])
                cur.triggers += c.triggers.map { $0.map(f) }
                cur.synonyms += c.synonyms.map(f)
                concepts[key] = cur
            }
            for (id, names) in l.statusSynonyms {
                statusSynonyms[id, default: []] += names.map(f)
            }
            drinkTranslations += l.drinkTranslations.map { (f($0.english), f($0.local)) }
            questionOpenings += l.questionOpenings.map(words)
        }
        journalConcepts = conceptOrder.map { concepts[$0]! }
        // Longest openings first, so "hast du heute" is stripped before "hast du".
        questionOpenings.sort { $0.count > $1.count }
    }

    /// The lexicon for a locale: its own language first, then every other built-in language.
    static func forLocale(_ locale: String) -> UtteranceLexicon {
        let code = String(locale.lowercased().prefix { $0.isLetter })
        return code == "de" ? german : english
    }

    private static let german = UtteranceLexicon(languages: [.german, .english])
    private static let english = UtteranceLexicon(languages: [.english, .german])

    // MARK: Numbers

    /// The value of one number word, including German compounds ("zweihundertfünfzig", "zweieinhalb",
    /// "dreiundzwanzig"). nil for anything that is not wholly a number.
    func numberValue(ofWord w: String) -> Double? {
        if let v = numberWords[w] { return v }
        guard compoundNumbers, w.count > 3 else { return nil }
        return compound(w)
    }

    private func compound(_ s: Substring) -> Double? {
        if s.isEmpty { return nil }
        if let v = numberWords[String(s)] { return v }
        // Only "ein" is glued in front of hundert/tausend/einhalb ("einhundert"); "eins" stands alone.
        if s == "ein" { return 1 }
        if s.hasSuffix("einhalb") {
            let head = s.dropLast("einhalb".count)
            guard let v = compound(head) else { return nil }
            return v + 0.5
        }
        for (word, scale) in [("tausend", 1000.0), ("hundert", 100.0)] {
            if let r = s.range(of: word) {
                let left = s[s.startIndex..<r.lowerBound]
                let right = s[r.upperBound...]
                let l = left.isEmpty ? 1 : compound(left)
                let rr = right.isEmpty ? 0 : compound(right)
                guard let l, let rr, l < scale else { return nil }
                return l * scale + rr
            }
        }
        if let r = s.range(of: "und") {
            guard let u = compound(s[s.startIndex..<r.lowerBound]), let t = compound(s[r.upperBound...]),
                  u >= 1, u < 10, t >= 20, t < 100, t.truncatingRemainder(dividingBy: 10) == 0 else { return nil }
            return u + t
        }
        return nil
    }

    private func compound(_ s: String) -> Double? { compound(Substring(s)) }
}

/// Text helpers shared by the lexicon and the reader.
enum UtteranceText {
    /// Lower case, no diacritics, "ß" as "ss", typographic apostrophes dropped.
    static func fold(_ s: String) -> String {
        var t = s.lowercased().replacingOccurrences(of: "ß", with: "ss")
        t = t.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return t
    }

    /// Folded words of a name, split like a sentence: at spaces and punctuation and between letters and
    /// digits ("Red Bull 250ml" -> red, bull, 250, ml).
    static func words(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var curIsDigit = false
        for c in fold(s) {
            if c == "'" || c == "\u{2019}" { continue }
            let isLetter = c.isLetter
            let isDigit = c.isNumber && c.isASCII
            guard isLetter || isDigit else {
                if !cur.isEmpty { out.append(cur); cur = "" }
                continue
            }
            if !cur.isEmpty, curIsDigit != isDigit { out.append(cur); cur = "" }
            cur.append(c)
            curIsDigit = isDigit
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }
}
