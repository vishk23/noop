import Foundation

// MARK: - Two modes, and "How was yesterday?" (Training Load plan §9.3 "Quer durch alles", §9.7 Q72)
//
// Simple shows what to do and why in a sentence; Detailed adds the bands, the method and the Lab. Both read the same
// data (Q44). Simple is the start for beginners and walkers; nobody is switched automatically, but after about four
// weeks the app offers Detailed once. The morning question "How was yesterday?" (Q72) folds the soreness question
// (Q11) and the effort of a detected session (Q12) into one card, and is off in Simple.

public enum TrainingDetailMode: String, Codable, CaseIterable, Sendable {
    case simple, detailed

    /// The setting both platforms keep the mode under.
    public static let settingKey = "training.detailMode"
    /// The day the one offer of Detailed was shown or answered, so it is made once.
    public static let offerKey = "training.detailModeOffered"
    /// Days of use after which Simple offers Detailed once.
    public static let offerAfterDays = 28

    /// The mode: the wearer's choice when made, else Simple for someone new (a beginner or a new walker), Detailed
    /// for someone with a training history. Starting a plan never changes the mode of someone who already trains:
    /// nobody is switched without choosing it (§9.3).
    public static func resolve(stored: String?, hasTrainingHistory: Bool, walksByPlan: Bool) -> TrainingDetailMode {
        if let raw = stored, let mode = TrainingDetailMode(rawValue: raw) { return mode }
        return hasTrainingHistory ? .detailed : .simple
    }

    /// Whether to offer Detailed now: in Simple, never offered before, and the wearer has trained for about four
    /// weeks (their first training day lies `offerAfterDays` back).
    public static func shouldOffer(mode: TrainingDetailMode, offered: String?, firstTrainingDay: String?,
                                   today: String) -> Bool {
        guard mode == .simple, offered == nil, let first = firstTrainingDay else { return false }
        return StrengthSession.daysBetween(first, and: today) >= offerAfterDays
    }
}

/// The answers to "How was yesterday?" (Q72): how hard it felt and whether the muscles are sore. Effort goes into the
/// session's own rating (`TrainingSessionRating`), so there is one rating per session; soreness is kept here by day.
public enum YesterdayCheck {
    public enum Effort: String, Codable, CaseIterable, Sendable {
        case easy, moderate, hard

        /// The session rating (CR-10) an answer stands for: the middle of each third.
        public var rpe: Double {
            switch self {
            case .easy: return 3
            case .moderate: return 5
            case .hard: return 8
            }
        }
    }

    public enum Soreness: String, Codable, CaseIterable, Sendable {
        case none, some, alot
    }

    /// The soreness answers by day under one setting on both platforms (`ledgerKey`), the last `keepDays` kept.
    public static let ledgerKey = "training.soreness"
    static let keepDays = 60

    public static func soreness(_ defaults: UserDefaults = .standard) -> [String: Soreness] {
        guard let text = defaults.string(forKey: ledgerKey), let data = text.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return raw.compactMapValues(Soreness.init(rawValue:))
    }

    /// Records the answer for `day` (the day the soreness is felt).
    public static func record(_ s: Soreness, day: String, defaults: UserDefaults = .standard) {
        var all = soreness(defaults).mapValues(\.rawValue)
        all[day] = s.rawValue
        if all.count > keepDays {
            for key in all.keys.sorted().prefix(all.count - keepDays) { all[key] = nil }
        }
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            defaults.set(text, forKey: ledgerKey)
        }
    }

    /// Whether today's question is still open: a session yesterday or today to ask about, and no soreness answer yet.
    public static func isOpen(today: String, hasSessionToAsk: Bool, defaults: UserDefaults = .standard) -> Bool {
        hasSessionToAsk && soreness(defaults)[today] == nil
    }
}
