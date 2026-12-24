import Foundation

/// One word of a sentence after numbers are read. A number token keeps the words it was read from in
/// `text`, so a name that happens to contain a number word still matches.
struct UtteranceToken: Equatable, Sendable {
    var text: String
    var number: Double?
    /// "a", "ein": counts as one in "ein Espresso", but is never a measured value ("mood is a 4").
    var isArticle = false

    var isNumber: Bool { number != nil }
}

/// Splits a sentence into clauses of tokens: numbers read (digits, words, German compounds, decimal comma
/// and point, "and a half"), separators ("und", "plus", commas) between clauses.
enum UtteranceTokenizer {
    private enum Raw: Equatable {
        case word(String)
        case digits(String)
        case separator
    }

    static func clauses(_ text: String, lexicon: UtteranceLexicon) -> [[UtteranceToken]] {
        let raws = rawTokens(UtteranceText.fold(text), lexicon: lexicon)
        let tokens = readNumbers(raws, lexicon: lexicon)
        var clauses: [[UtteranceToken]] = [[]]
        for t in tokens {
            if t == nil {
                if !(clauses.last?.isEmpty ?? true) { clauses.append([]) }
            } else {
                clauses[clauses.count - 1].append(t!)
            }
        }
        return clauses.filter { !$0.isEmpty }
    }

    // MARK: Characters to raw words

    private static func rawTokens(_ s: String, lexicon: UtteranceLexicon) -> [Raw] {
        var out: [Raw] = []
        var word = ""
        var digits = ""
        let chars = Array(s)
        func flush() {
            if !word.isEmpty {
                splitGluedTimes(word, lexicon: lexicon, into: &out)
                word = ""
            }
            if !digits.isEmpty { out.append(.digits(digits)); digits = "" }
        }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isNumber, c.isASCII {
                if !word.isEmpty { flush() }
                digits.append(c)
            } else if (c == "." || c == ","), !digits.isEmpty, i + 1 < chars.count, chars[i + 1].isNumber,
                      !digits.contains(".") {
                // A decimal point or comma sits between two digits ("82,5", "1.5"); anywhere else it ends
                // a clause.
                digits.append(".")
            } else if c.isLetter {
                if !digits.isEmpty { flush() }
                word.append(c)
            } else if c == "'" || c == "\u{2019}" {
                // "didn't" -> "didnt", "I'm" -> "im".
                i += 1
                continue
            } else {
                flush()
                switch c {
                case ",", ".", ";", "!", "?", "\n", "+", "&": out.append(.separator)
                case "\u{00D7}", "*": out.append(.word("x"))
                case "@": out.append(.word("at"))
                default: break
                }
            }
            i += 1
        }
        flush()
        return out
    }

    /// "dreimal" -> "drei" "mal": German glues the times word onto the number.
    private static func splitGluedTimes(_ w: String, lexicon: UtteranceLexicon, into out: inout [Raw]) {
        if w.count > 3, w.hasSuffix("mal") {
            let head = String(w.dropLast(3))
            if lexicon.numberValue(ofWord: head) != nil || lexicon.articles.contains(head) {
                out.append(.word(head))
                out.append(.word("mal"))
                return
            }
        }
        out.append(.word(w))
    }

    // MARK: Raw words to tokens

    private enum Kind { case digits, word, article, half, scale }

    private struct Num {
        var kind: Kind
        var value: Double
        var text: String
    }

    private static func num(_ r: Raw?, _ lexicon: UtteranceLexicon) -> Num? {
        switch r {
        case .digits(let d)?:
            return Double(d).map { Num(kind: .digits, value: $0, text: d) }
        case .word(let w)?:
            if lexicon.articles.contains(w) { return Num(kind: .article, value: 1, text: w) }
            if lexicon.halves.contains(w) { return Num(kind: .half, value: 0.5, text: w) }
            if let s = lexicon.scales[w] { return Num(kind: .scale, value: s, text: w) }
            if let v = lexicon.numberValue(ofWord: w) { return Num(kind: .word, value: v, text: w) }
            return nil
        default:
            return nil
        }
    }

    private static func word(_ r: Raw?) -> String? {
        if case .word(let w)? = r { return w }
        return nil
    }

    /// Reads numbers; nil entries are clause separators.
    private static func readNumbers(_ raws: [Raw], lexicon: UtteranceLexicon) -> [UtteranceToken?] {
        var out: [UtteranceToken?] = []
        func at(_ i: Int) -> Raw? { i < raws.count ? raws[i] : nil }
        func isConnector(_ i: Int) -> Bool { word(at(i)).map { lexicon.connectors.contains($0) } ?? false }
        func isHalf(_ i: Int) -> Bool { num(at(i), lexicon)?.kind == .half }
        func isArticle(_ i: Int) -> Bool { num(at(i), lexicon)?.kind == .article }

        var i = 0
        while i < raws.count {
            let raw = raws[i]
            if raw == .separator { out.append(nil); i += 1; continue }
            guard let first = num(raw, lexicon) else {
                let w = word(raw) ?? ""
                if lexicon.connectors.contains(w) || lexicon.separators.contains(w) {
                    out.append(nil)
                } else {
                    out.append(UtteranceToken(text: w))
                }
                i += 1
                continue
            }
            // "a half", "ein halber" -> one half; "half a" -> one half.
            if first.kind == .article, isHalf(i + 1) {
                out.append(UtteranceToken(text: first.text + " " + (word(at(i + 1)) ?? ""), number: 0.5))
                i += 2
                continue
            }
            if first.kind == .half {
                var j = i + 1
                if isArticle(j) { j += 1 }
                out.append(UtteranceToken(text: first.text, number: 0.5))
                i = j
                continue
            }

            var total = 0.0
            var current = first.value
            var lastKind = first.kind
            var texts = [first.text]
            var j = i + 1
            var merged = false
            while j < raws.count {
                // "two and a half", "zwei und ein halb", "two hundred and fifty".
                if isConnector(j) {
                    if isHalf(j + 1) {
                        current += 0.5; texts += ["and", "half"]; j += 2; merged = true
                        break
                    }
                    if isArticle(j + 1), isHalf(j + 2) {
                        current += 0.5; texts += ["and", "a", "half"]; j += 3; merged = true
                        break
                    }
                    if total + current >= 100, current.truncatingRemainder(dividingBy: 100) == 0,
                       let nx = num(at(j + 1), lexicon), nx.kind == .word, nx.value < 100 {
                        current += nx.value; texts += [nx.text]; j += 2; merged = true; lastKind = .word
                        continue
                    }
                    break
                }
                guard let nx = num(at(j), lexicon) else { break }
                if nx.kind == .article || nx.kind == .half { break }
                if nx.kind == .digits, lastKind == .digits { break }
                if nx.kind == .scale {
                    if nx.value == 100, current < 100 {
                        current = max(current, 1) * 100
                    } else if nx.value == 1000, total + current < 1000 {
                        total = (total + max(current, 1)) * 1000
                        current = 0
                    } else {
                        break
                    }
                } else {
                    let v = nx.value
                    let c = current
                    guard v == v.rounded(), c == c.rounded() else { break }
                    let tensOnly = c.truncatingRemainder(dividingBy: 10) == 0
                        && c.truncatingRemainder(dividingBy: 100) >= 20
                    let hundredsOnly = c >= 100 && c.truncatingRemainder(dividingBy: 100) == 0
                    let afterThousand = c == 0 && total > 0 && v < 1000
                    if (v < 10 && (tensOnly || hundredsOnly)) || (v >= 10 && v < 100 && hundredsOnly) || afterThousand {
                        current += v
                    } else {
                        break
                    }
                }
                texts.append(nx.text)
                lastKind = nx.kind
                merged = true
                j += 1
            }
            var value = total + current
            // "zweiundachtzig komma fünf", "eighty two point five".
            if let w = word(at(j)), lexicon.decimalWords.contains(w), let d = num(at(j + 1), lexicon),
               d.kind == .digits || d.kind == .word, d.value == d.value.rounded(), d.value >= 0, d.value < 100 {
                let places = d.kind == .digits ? Double(d.text.count) : (d.value < 10 ? 1 : 2)
                value += d.value / pow(10, places)
                texts += [w, d.text]
                j += 2
                merged = true
            }
            let article = first.kind == .article && !merged
            out.append(UtteranceToken(text: texts.joined(separator: " "), number: value, isArticle: article))
            i = j
        }
        return out
    }
}
