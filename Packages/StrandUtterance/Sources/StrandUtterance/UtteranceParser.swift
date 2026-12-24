import Foundation

/// Reads a spoken sentence into log intents. Deterministic: the same sentence, locale and context always
/// give the same reading.
///
/// The sentence is split into clauses ("und", "and", "plus", commas); each clause is read by a fixed chain
/// of readers that claim the words they use, so one word never feeds two entries:
/// sets and rest (only in a workout), the wearer's own names (drinks, statuses, journal topics), caffeine
/// in mg, body weight, a numbered mood, water, and last mood words. Confidence is the weakest entry's,
/// lowered for every word nothing claimed; a sentence with no entry reads as `.none`.
public enum UtteranceParser {
    public static func parse(_ text: String, locale: String, context: UtteranceContext = .init()) -> UtteranceParse {
        let lexicon = UtteranceLexicon.forLocale(locale)
        let clauses = UtteranceTokenizer.clauses(text, lexicon: lexicon)
        guard !clauses.isEmpty else { return .none }
        let names = NameTable(context: context, lexicon: lexicon)
        var found: [Found] = []
        var penalty = 1.0
        for (index, tokens) in clauses.enumerated() {
            var reader = ClauseReader(tokens: tokens, lexicon: lexicon, names: names, context: context)
            reader.read()
            found += reader.found.map { var f = $0; f.position += index * 10_000; return f }
            penalty *= reader.leftoverPenalty
        }
        guard !found.isEmpty else { return .none }
        found.sort { $0.position < $1.position }
        let confidence = (found.map(\.confidence).min() ?? 0) * max(penalty, 0.3)
        return UtteranceParse(intents: found.map(\.intent), confidence: (confidence * 100).rounded() / 100)
    }
}

// MARK: - Reading one clause

struct Found {
    var intent: UtteranceIntent
    var confidence: Double
    var position: Int
}

/// The wearer's names as token phrases, with the built-in synonyms of every language added.
struct NameTable {
    enum Category: Int { case drink, status, journal }

    struct Entry {
        var phrase: [String]
        var category: Category
        var id: String
        var mg: Double?
    }

    var entries: [Entry] = []
    /// Drinks whose names say coffee, for a bare "Kaffee".
    var coffeeDrinks: [UtteranceContext.Named] = []

    init(context: UtteranceContext, lexicon: UtteranceLexicon) {
        func phrase(_ s: String) -> [String] { UtteranceText.words(s) }
        func add(_ names: [String], _ category: Category, _ id: String, _ mg: Double?) {
            var seen = Set<[String]>()
            for n in names {
                let p = phrase(n)
                guard !p.isEmpty, seen.insert(p).inserted else { continue }
                entries.append(Entry(phrase: p, category: category, id: id, mg: mg))
            }
        }
        for d in context.drinks {
            var names = d.names.map(UtteranceText.fold)
            for n in names {
                for t in lexicon.drinkTranslations {
                    if n == t.english { names.append(t.local) }
                    if n == t.local { names.append(t.english) }
                }
            }
            add(names, .drink, d.id, d.mg)
            let joined = names.joined(separator: " ")
            if ["coffee", "kaffee", "espresso", "latte", "cappuccino", "americano", "flat white", "mocha"]
                .contains(where: { joined.contains($0) }), (d.mg ?? 0) > 0 {
                coffeeDrinks.append(d)
            }
        }
        for s in context.statuses {
            add(s.names + (lexicon.statusSynonyms[s.id] ?? []), .status, s.id, nil)
        }
        for q in context.journalQuestions {
            var names: [String] = []
            for n in q.names {
                let words = phrase(n)
                names.append(words.joined(separator: " "))
                // The question without its opening: "Did you take magnesium?" -> "take magnesium".
                var rest = words
                for opening in lexicon.questionOpenings where rest.starts(with: opening) {
                    rest.removeFirst(opening.count)
                }
                if !rest.isEmpty, rest != words { names.append(rest.joined(separator: " ")) }
                let wordSet = Set(words)
                for concept in lexicon.journalConcepts
                where concept.triggers.contains(where: { $0.allSatisfy { t in wordSet.contains(t) } }) {
                    names += concept.synonyms
                }
            }
            add(names, .journal, q.id, nil)
        }
        // Longest phrases first; on a tie the earlier category wins (a drink before a journal topic).
        entries.sort {
            $0.phrase.count != $1.phrase.count ? $0.phrase.count > $1.phrase.count
                : $0.category.rawValue < $1.category.rawValue
        }
    }
}

struct ClauseReader {
    let tokens: [UtteranceToken]
    let lexicon: UtteranceLexicon
    let names: NameTable
    let context: UtteranceContext
    var used: [Bool]
    var found: [Found] = []
    /// Which found entry each named drink is, for an "80 mg" that belongs to it.
    private var drinkFound: [Int] = []
    private var hadNamedMatch = false

    init(tokens: [UtteranceToken], lexicon: UtteranceLexicon, names: NameTable, context: UtteranceContext) {
        self.tokens = tokens
        self.lexicon = lexicon
        self.names = names
        self.context = context
        self.used = Array(repeating: false, count: tokens.count)
    }

    mutating func read() {
        if context.inWorkout {
            readSets()
            readReps()
            readRest(requireRestWord: false)
        }
        readNames()
        readCoffeeFallback()
        readMilligrams()
        readWeight()
        readNumberedMood()
        readWater()
        readMoodWords()
    }

    /// Every content word nothing claimed lowers the reading; a stray number more so.
    var leftoverPenalty: Double {
        var p = 1.0
        for (i, t) in tokens.enumerated() where !used[i] {
            if let n = t.number {
                if !t.isArticle, n != 0 { p *= 0.8 }
            } else if t.text.count >= 3, !lexicon.fillers.contains(t.text), !lexicon.negations.contains(t.text) {
                p *= 0.85
            }
        }
        return p
    }

    // MARK: Token helpers

    private func token(_ i: Int) -> UtteranceToken? { i >= 0 && i < tokens.count ? tokens[i] : nil }

    /// A measured number at `i`: not an article, not yet claimed.
    private func value(_ i: Int) -> Double? {
        guard let t = token(i), !used[i], !t.isArticle else { return nil }
        return t.number
    }

    /// A count at `i`: a number or an article.
    private func count(_ i: Int) -> Double? {
        guard let t = token(i), !used[i] else { return nil }
        return t.number
    }

    private func text(_ i: Int) -> String? {
        guard let t = token(i), !used[i] else { return nil }
        return t.text
    }

    private static func wordMatches(_ token: String, _ word: String) -> Bool {
        if token == word { return true }
        // Plural and case endings: "Kaffees", "Liters", "Gläser"/"glaser" from "glas".
        return word.count >= 4 && token.hasPrefix(word) && token.count - word.count <= 2
    }

    /// The phrase at `i`, unclaimed and matching word by word (numbers only by their exact words).
    private func matches(_ phrase: [String], at i: Int) -> Bool {
        guard i >= 0, i + phrase.count <= tokens.count else { return false }
        for (k, w) in phrase.enumerated() {
            let t = tokens[i + k]
            if used[i + k] { return false }
            if t.isNumber ? t.text != w : !Self.wordMatches(t.text, w) { return false }
        }
        return true
    }

    /// Length of the longest of `phrases` at `i`.
    private func matchLength(_ phrases: [[String]], at i: Int) -> Int? {
        phrases.filter { matches($0, at: i) }.map(\.count).max()
    }

    private func matchLength(_ words: Set<String>, at i: Int) -> Int? {
        guard let t = text(i) else { return nil }
        if words.contains(t) { return 1 }
        // Two-word entries ("sets of", "sätze à").
        if let n = text(i + 1), words.contains(t + " " + n) { return 2 }
        return nil
    }

    private func unit(_ table: [String: Double], at i: Int) -> Double? {
        guard let t = text(i), token(i)?.isNumber == false else { return nil }
        return table[t]
    }

    /// Position of the first unclaimed match of `phrases` anywhere in the clause.
    private func find(_ phrases: [[String]]) -> (index: Int, length: Int)? {
        for i in tokens.indices { if let n = matchLength(phrases, at: i) { return (i, n) } }
        return nil
    }

    private func find(_ words: Set<String>) -> Int? {
        tokens.indices.first { i in text(i).map { words.contains($0) } ?? false }
    }

    private mutating func claim(_ range: Range<Int>) {
        for i in range where i >= 0 && i < used.count { used[i] = true }
    }

    /// A negation within the three words before `i` ("kein", "no", "nicht").
    private func negated(before i: Int) -> Bool {
        (max(0, i - 3)..<i).contains { lexicon.negations.contains(tokens[$0].text) }
    }

    private func negationIndex(before i: Int) -> Int? {
        (max(0, i - 3)..<i).last { lexicon.negations.contains(tokens[$0].text) }
    }

    private mutating func add(_ intent: UtteranceIntent, _ confidence: Double, at position: Int) {
        found.append(Found(intent: intent, confidence: confidence, position: position))
    }

    // MARK: Workout

    /// "3 mal 10 mit 60 Kilo", "3x10 at 60", "3 sets of 10", "drei Sätze à zehn".
    private mutating func readSets() {
        for i in tokens.indices {
            guard let s = value(i), s >= 1, s <= 20, s == s.rounded() else { continue }
            guard let c = matchLength(lexicon.setConnectors, at: i + 1) else { continue }
            var j = i + 1 + c
            if token(j)?.isArticle == true, value(j + 1) != nil { j += 1 }
            guard let r = value(j), r >= 1, r <= 100, r == r.rounded() else { continue }
            j += 1
            if matchLength(lexicon.repWords, at: j) != nil { j += 1 }
            let (load, end) = readLoad(from: j)
            claim(i..<end)
            add(.strengthSets(sets: Int(s), reps: Int(r), weightKg: load), 1.0, at: i)
        }
    }

    /// "10 Wiederholungen mit 60 Kilo", "12 reps at 40": one set.
    private mutating func readReps() {
        for i in tokens.indices {
            guard let r = value(i), r >= 1, r <= 100, r == r.rounded(),
                  matchLength(lexicon.repWords, at: i + 1) != nil else { continue }
            let (load, end) = readLoad(from: i + 2)
            claim(i..<end)
            add(.strengthSets(sets: 1, reps: Int(r), weightKg: load), 1.0, at: i)
        }
    }

    /// The load after a set: "mit 60 Kilo", "at 135 lb", "@ 60", or bodyweight. Returns the end index.
    private func readLoad(from j: Int) -> (Double?, Int) {
        if let n = matchLength(lexicon.bodyweightWords, at: j) { return (nil, j + n) }
        var k = j
        if let p = text(k), lexicon.loadPrepositions.contains(p) { k += 1 }
        guard k > j || value(k) != nil, let w = value(k), w > 0, w <= 1000 else { return (nil, j) }
        if let f = unit(lexicon.weightUnits, at: k + 1) { return (w * f, k + 2) }
        return (w * contextFactor, k + 1)
    }

    private var contextFactor: Double {
        context.weightUnit.lowercased().hasPrefix("lb") ? 0.45359237 : 1
    }

    /// "90 Sekunden Pause", "2 minutes rest", "eineinhalb Minuten", "1 minute 30".
    private mutating func readRest(requireRestWord: Bool) {
        let restAt = find(lexicon.restWords)
        if requireRestWord, restAt == nil { return }
        for i in tokens.indices {
            guard let v = value(i), let f = unit(lexicon.timeUnits, at: i + 1) else { continue }
            var seconds = v * f
            var end = i + 2
            if f == 60, let extra = value(end), extra < 60 {
                seconds += extra
                end += 1
                if let g = unit(lexicon.timeUnits, at: end), g == 1 { end += 1 }
            }
            let s = Int(seconds.rounded())
            guard s >= 1, s <= 3600 else { continue }
            claim(i..<end)
            var confidence = 0.85
            if let r = restAt, !used[r] { claim(r..<(r + 1)); confidence = 1.0 }
            else if restAt != nil { confidence = 1.0 }
            add(.rest(seconds: s), confidence, at: i)
            return
        }
    }

    // MARK: The wearer's names

    private mutating func readNames() {
        for entry in names.entries {
            var i = 0
            while i + entry.phrase.count <= tokens.count {
                guard matches(entry.phrase, at: i) else { i += 1; continue }
                let end = i + entry.phrase.count
                claim(i..<end)
                hadNamedMatch = true
                switch entry.category {
                case .drink: readDrink(entry, at: i, end: end)
                case .status:
                    if negated(before: i) {
                        if let n = negationIndex(before: i) { claim(n..<(n + 1)) }
                    } else {
                        add(.activityStatus(id: entry.id), 1.0, at: i)
                    }
                case .journal: readJournal(entry, at: i, end: end)
                }
                i = end
            }
        }
    }

    /// The count before a drink, over vessels and sizes ("zwei große Tassen Kaffee"). Claims what it read.
    private mutating func countBefore(_ i: Int) -> (count: Double, explicit: Bool) {
        var k = i - 1
        while k >= 0, k >= i - 4, !used[k] {
            let t = tokens[k]
            if let n = t.number {
                claim(k..<i)
                return (n, true)
            }
            if lexicon.containers[t.text] != nil || lexicon.sizeWords.contains(t.text) {
                k -= 1
                continue
            }
            break
        }
        // Vessels between the count and the name belong to the drink even without a count.
        claim((k + 1)..<i)
        return (1, false)
    }

    private mutating func readDrink(_ entry: NameTable.Entry, at i: Int, end: Int) {
        if negated(before: i) {
            if let n = negationIndex(before: i) { claim(n..<i) }
            return
        }
        let (n, _) = countBefore(i)
        guard let mg = entry.mg, mg > 0, n > 0, n <= 10 else { return }
        let count = max(1, Int(n.rounded()))
        drinkFound.append(found.count)
        add(.caffeine(drinkId: entry.id, mg: mg * n, count: count), 1.0, at: i)
    }

    private mutating func readJournal(_ entry: NameTable.Entry, at i: Int, end: Int) {
        var yes = true
        if let n = negationIndex(before: i) {
            yes = false
            claim(n..<(n + 1))
        }
        // "Alkohol: nein", "alcohol yes".
        if let after = text(end) {
            if lexicon.noWords.contains(after) || lexicon.negations.contains(after) {
                yes = false; claim(end..<(end + 1))
            } else if lexicon.yesWords.contains(after) {
                yes = true; claim(end..<(end + 1))
            }
        }
        if let before = text(i - 1), lexicon.yesWords.contains(before) { claim((i - 1)..<i) }
        // A count before the topic ("zwei Bier") is part of the answer, not a stray number.
        if let k = (max(0, i - 2)..<i).last(where: { !used[$0] && tokens[$0].isNumber }) { claim(k..<i) }
        add(.journal(questionId: entry.id, yes: yes), 1.0, at: i)
    }

    /// A bare "Kaffee" when no drink name matched: the wearer's coffee drink, if they have one.
    private mutating func readCoffeeFallback() {
        guard let i = find(lexicon.coffeeWords) else { return }
        claim(i..<(i + 1))
        if negated(before: i) { return }
        guard let drink = names.coffeeDrinks.first, let mg = drink.mg else { return }
        let (n, _) = countBefore(i)
        guard n > 0, n <= 10 else { return }
        drinkFound.append(found.count)
        add(.caffeine(drinkId: drink.id, mg: mg * n, count: max(1, Int(n.rounded()))),
            names.coffeeDrinks.count == 1 ? 0.85 : 0.7, at: i)
    }

    /// "100 mg Koffein"; "Espresso mit 80 mg" sets that drink's amount.
    private mutating func readMilligrams() {
        for i in tokens.indices {
            guard let v = value(i), let u = text(i + 1), lexicon.milligramUnits.contains(u) else { continue }
            let journalHere = found.contains { if case .journal = $0.intent { return true }; return false }
            if journalHere { return }
            claim(i..<(i + 2))
            if let d = drinkFound.last, case .caffeine(let id, _, let count) = found[d].intent {
                found[d].intent = .caffeine(drinkId: id, mg: v, count: count)
                return
            }
            var confidence = 0.7
            if let c = find(lexicon.caffeineWords.map { [$0] }) {
                claim(c.index..<(c.index + 1))
                confidence = 1.0
            }
            add(.caffeine(drinkId: nil, mg: v, count: 1), confidence, at: i)
            return
        }
    }

    // MARK: Body weight

    /// "82,5 Kilo", "182 pounds", "ich wiege 82": a number with a weight unit, or a bare number after a
    /// weigh word, read in the wearer's unit.
    private mutating func readWeight() {
        let verb = find(lexicon.weighWords)
        if context.inWorkout, verb == nil { return }
        for i in tokens.indices {
            guard let v = value(i), let f = unit(lexicon.weightUnits, at: i + 1) else { continue }
            let kg = v * f
            guard kg >= 20, kg <= 400 else { continue }
            claim(i..<(i + 2))
            if let verb { claim(verb.index..<(verb.index + verb.length)) }
            add(.weight(kg: kg), 1.0, at: i)
            return
        }
        guard let verb else { return }
        for i in tokens.indices {
            guard let v = value(i) else { continue }
            let kg = v * contextFactor
            guard kg >= 20, kg <= 400 else { continue }
            claim(i..<(i + 1))
            claim(verb.index..<(verb.index + verb.length))
            add(.weight(kg: kg), 0.9, at: i)
            return
        }
    }

    // MARK: Mood

    /// "Stimmung 4", "mood is a 4", "Laune: 3 von 5".
    private mutating func readNumberedMood() {
        guard let cue = find(lexicon.moodCues) else { return }
        var k = cue.index + cue.length
        var skipped = 0
        while k < tokens.count, skipped < 3, !used[k] {
            let t = tokens[k]
            if t.isArticle || (!t.isNumber && lexicon.linkWords.contains(t.text)) {
                k += 1; skipped += 1; continue
            }
            break
        }
        guard let v = value(k), v == v.rounded(), v >= 1, v <= 5 else { return }
        var end = k + 1
        // "3 von 5", "3 out of 5".
        if let w = text(end), ["von", "of", "out"].contains(w) {
            var m = end + 1
            if text(m) == "of" { m += 1 }
            if value(m) == 5 { end = m + 1 }
        }
        claim(cue.index..<end)
        add(.mood(value: Int(v)), 1.0, at: cue.index)
    }

    private mutating func readMoodWords() {
        let cue = find(lexicon.moodCues)
        let sorted = lexicon.moodWords.sorted { $0.phrase.count > $1.phrase.count }
        for i in tokens.indices {
            guard let hit = sorted.first(where: { matches($0.phrase, at: i) }) else { continue }
            let end = i + hit.phrase.count
            var value = hit.value
            var confidence: Double
            let content = tokens.indices.filter { !used[$0] && !lexicon.fillers.contains(tokens[$0].text) }
            if cue != nil {
                confidence = 1.0
            } else if found.isEmpty, tokens.count <= 4, content.count <= 2 {
                confidence = 0.75
            } else {
                continue
            }
            if let n = negationIndex(before: i) {
                // "nicht gut", "not bad".
                value = [1: 3, 2: 3, 3: 2, 4: 2, 5: 3][value] ?? 3
                confidence = min(confidence, 0.8)
                claim(n..<(n + 1))
            }
            claim(i..<end)
            if let cue { claim(cue.index..<(cue.index + cue.length)) }
            add(.mood(value: value), confidence, at: i)
            return
        }
    }

    // MARK: Water

    /// "500 ml Wasser", "zwei Gläser Wasser", "a bottle of water", "1,5 Liter", "einen halben Liter".
    private mutating func readWater() {
        let water = find(lexicon.waterWords)
        if let water, negated(before: water.index) {
            claim(water.index..<(water.index + water.length))
            return
        }
        var ml: Double?
        var at = 0
        var fromVessel = false
        for i in tokens.indices {
            guard let n = count(i), let f = unit(lexicon.volumeUnits, at: i + 1) else { continue }
            ml = n * f
            at = i
            claim(i..<(i + 2))
            break
        }
        if ml == nil {
            for i in tokens.indices {
                guard let size = unit(lexicon.containers, at: i) else { continue }
                var n = 1.0
                var start = i
                var k = i - 1
                while k >= 0, k >= i - 3, !used[k] {
                    if let c = tokens[k].number { n = c; start = k; break }
                    if lexicon.sizeWords.contains(tokens[k].text) { k -= 1; continue }
                    break
                }
                ml = n * size
                at = start
                fromVessel = true
                claim(start..<(i + 1))
                break
            }
        }
        var confidence: Double
        if let water {
            claim(water.index..<(water.index + water.length))
            if ml == nil {
                // "Wasser" alone, or "zwei Wasser": a glass each; "500 Wasser": millilitres.
                if let n = value(water.index - 1) ?? count(water.index - 1) {
                    claim((water.index - 1)..<water.index)
                    if n >= 50 { ml = n; confidence = 0.8 } else { ml = n * 250; confidence = 0.75 }
                } else {
                    ml = 250
                    confidence = 0.65
                }
                at = water.index
            } else {
                confidence = 1.0
            }
        } else {
            // An amount with no drink named belongs to water; beside a named drink it is that drink's.
            guard ml != nil, !hadNamedMatch else { return }
            confidence = fromVessel ? 0.7 : 0.8
        }
        guard let amount = ml, amount > 0, amount <= 5_000 else { return }
        add(.hydration(ml: (amount * 10).rounded() / 10), confidence, at: at)
    }
}
