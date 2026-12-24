import Foundation

// JournalCauseMatch.swift — which causes a journal day names (being unwell, alcohol, travel, stress, a hard
// workout, caffeine), in the core so the body-signal notice on iOS and "What works for you" on both platforms read the
// same answer (2026-12-01; before, the rule lived only in the iOS app as `JournalCause`).
//
// A cause the app writes itself carries a fixed key in the entry's notes, so it reads the same in every language.
// Imported WHOOP questions have no key; they are read by whole English words, never by fragments ("ill" must not
// match "still").
//
// Analysis migration required: no for the move. The behaviour keys (journal plan 2026-12-07) change what it finds
// for imported answers in other languages: yes, carried by AI-40 with the journal's reader switch.

public enum JournalCauseMatch: String, CaseIterable, Sendable {
    case sick, alcohol, travel, stress, hardWorkout, caffeine

    /// The key written into the entry's notes.
    public var key: String { "noop.cause.\(rawValue)" }

    /// Whole English words of imported questions, per cause.
    var words: [String] {
        switch self {
        case .sick: return ["sick", "ill", "unwell", "illness"]
        case .alcohol: return ["alcohol", "alcoholic", "drink", "drinks", "drank"]
        case .travel: return ["travel", "travelled", "traveled", "travelling", "traveling", "jet lag", "jetlag"]
        case .stress: return ["stress", "stressed", "stressful"]
        case .hardWorkout: return ["workout", "training", "exercise", "exercised"]
        case .caffeine: return ["caffeine", "caffeinated", "coffee", "espresso"]
        }
    }

    /// Journal behaviour keys (StrandCore's catalogue ids and feeling ends, `JournalAnswers`) per cause. A key
    /// names its cause in every language and wording, so an imported German "Alkohol konsumiert?" counts as
    /// alcohol, which the English words below never could.
    var behaviourKeys: Set<String> {
        switch self {
        case .sick: return ["sick"]
        case .alcohol: return ["alcohol"]
        case .travel: return ["travel"]
        case .stress: return ["tension.high"]
        case .hardWorkout: return []
        case .caffeine: return ["caffeine", "caffeine_late"]
        }
    }

    /// The causes named by these yes-answers.
    public static func present(in answers: [(question: String, notes: String?)]) -> Set<JournalCauseMatch> {
        var found = Set<JournalCauseMatch>()
        for answer in answers {
            if let notes = answer.notes, let keyed = allCases.first(where: { notes.contains($0.key) }) {
                found.insert(keyed)
                continue
            }
            if let byKey = allCases.first(where: { $0.behaviourKeys.contains(answer.question) }) {
                found.insert(byKey)
                continue
            }
            let q = answer.question.lowercased()
            for cause in allCases where cause.words.contains(where: { q.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }) {
                found.insert(cause)
            }
        }
        return found
    }

    /// The days on which a yes-answer names `cause`.
    public static func days(of cause: JournalCauseMatch,
                            in answers: [(day: String, question: String, notes: String?)]) -> Set<String> {
        Set(answers.filter { present(in: [(question: $0.question, notes: $0.notes)]).contains(cause) }.map(\.day))
    }
}
