import Foundation
import StrandAnalytics

/// The causes a journal day can name that explain raised body signals: being unwell, alcohol, travel,
/// stress, a hard workout (2026-11-07).
///
/// A cause the app writes itself (the chips under a body-signal notice) carries a fixed key in the entry's
/// notes, so it reads the same in every language. Imported WHOOP questions have no key; they are read by
/// whole English words, as before, but no longer by fragments: "ill" used to match "still" or "Brille",
/// and the stress and travel answers never reached the warning at all.
///
/// Analysis migration required: no. The warning is worked out live from the journal each time and stored
/// nowhere.
enum JournalCause: String, CaseIterable {
    case sick, alcohol, travel, stress, hardWorkout

    /// The key written into the entry's notes (`JournalCauseMatch.key`).
    var key: String { JournalCauseMatch(rawValue: rawValue)!.key }

    /// The causes offered as chips under a notice. A hard workout is already known from the workouts.
    static let chips: [JournalCause] = [.sick, .alcohol, .travel, .stress]

    /// The journal entry a chip answers (journal plan 2026-12-07): stress is the high end of the tension scale.
    var behaviourKey: String {
        switch self {
        case .sick: return "sick"
        case .alcohol: return "alcohol"
        case .travel: return "travel"
        case .stress: return "tension.high"
        case .hardWorkout: return "hard_workout"
        }
    }

    /// The question shown in the journal for an entry the chip writes, in the app's language.
    var question: String {
        switch self {
        case .sick: return String(localized: "Felt unwell")
        case .alcohol: return String(localized: "Drank alcohol")
        case .travel: return String(localized: "Travelled")
        case .stress: return String(localized: "Was under stress")
        case .hardWorkout: return String(localized: "Hard or late workout")
        }
    }

    /// The chip's title.
    var chipTitle: String {
        switch self {
        case .sick: return String(localized: "Unwell")
        case .alcohol: return String(localized: "Alcohol")
        case .travel: return String(localized: "Travel")
        case .stress: return String(localized: "Stress")
        case .hardWorkout: return String(localized: "Hard workout")
        }
    }

    /// The causes named by these yes-answers, by the one core rule (`JournalCauseMatch`).
    static func present(in answers: [(question: String, notes: String?)]) -> Set<JournalCause> {
        Set(JournalCauseMatch.present(in: answers).compactMap { JournalCause(rawValue: $0.rawValue) })
    }
}
