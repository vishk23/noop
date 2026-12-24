import Foundation

// MARK: - Training Studio: what the training shows, in sentences
//
// Up to three sentences above the athlete profile's numbers (round-2 plan B.4.7), built only from values that are the
// wearer's own (basis `.personal` or `.measured`): which kind of session the wearer recovers from fastest and slowest,
// the weekdays that work best, and how much of a planned session is usually done. A population value never becomes a
// sentence about the wearer.
//
// Analysis migration required: no. Read from the stored profile when shown.

public enum StudioProfileStory {
    public enum Sentence: Equatable, Sendable {
        /// Recovery after `fast` takes about `fastHours`, after `slow` about `slowHours`.
        case recovers(fast: StudioRecoveryKind, fastHours: Int, slow: StudioRecoveryKind, slowHours: Int)
        /// The weekdays on which planned sessions happen most, best first.
        case bestDays([TrainingWeekday])
        /// The whole percent of a planned session's length usually trained.
        case keepsLength(percent: Int)
    }

    /// Recovery times this far apart are worth a sentence.
    static let recoveryGapHours = 6.0
    /// A weekday counts as a good day from this share of its planned sessions done.
    static let goodDayShare = 0.7

    public static func sentences(_ profile: AthleteProfile) -> [Sentence] {
        var out: [Sentence] = []
        let own = profile.recoveryHours.filter { $0.value.isOwn }
        if let fast = own.min(by: { ($0.value.value, $0.key.rawValue) < ($1.value.value, $1.key.rawValue) }),
           let slow = own.max(by: { ($0.value.value, $1.key.rawValue) < ($1.value.value, $0.key.rawValue) }),
           slow.value.value - fast.value.value >= recoveryGapHours {
            out.append(.recovers(fast: fast.key, fastHours: Int(fast.value.value.rounded()),
                                 slow: slow.key, slowHours: Int(slow.value.value.rounded())))
        }
        let days = profile.adherenceByWeekday.filter { $0.value.isOwn && $0.value.value >= goodDayShare }
            .sorted { ($1.value.value, $0.key.rawValue) < ($0.value.value, $1.key.rawValue) }
            .prefix(2).map(\.key)
        if !days.isEmpty, days.count < profile.adherenceByWeekday.filter({ $0.value.isOwn }).count {
            out.append(.bestDays(Array(days)))
        }
        if let kept = profile.durationKept, kept.isOwn {
            out.append(.keepsLength(percent: Int((min(kept.value, 1.5) * 100).rounded())))
        }
        return out
    }
}

extension StudioEstimate {
    /// Whether the value comes from the wearer's own data rather than a population figure.
    public var isOwn: Bool { basis != .population }
}
