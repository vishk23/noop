import Foundation
import StrandAnalytics

/// A Momentum row as the coach's starting point (owner 2026-11-28, "der Anlass reist mit"): asking about an opened
/// row hands the coach exactly what the row says, its headline, its detail, what it suggests doing and the figure
/// beside it, the way a metric card hands over its own summary. Shared with the Android core, which builds the same
/// context from the same message through `coach.card`.
///
/// Analysis migration required: no. Coach context only.
enum MomentumCoachContext {

    /// The card context for one Momentum message.
    static func card(_ m: MomentumMessage) -> CoachCardContext {
        CoachCardContext(title: m.headline, summary: summary(m), suggestions: [],
                         requiredPurposes: purposes(m.kind))
    }

    /// What the row shows, one fact per line, as the coach reads it.
    static func summary(_ m: MomentumMessage) -> String {
        var lines = ["Momentum row (\(m.kind.rawValue), \(m.tone.rawValue)): \(m.headline)"]
        if !m.detail.isEmpty { lines.append(m.detail) }
        if let action = m.actionLine, !action.isEmpty { lines.append("Suggested: \(action)") }
        if let delta = m.deltaText, !delta.isEmpty { lines.append("Shown beside it: \(delta)") }
        if let progress = m.progress { lines.append("Progress: \(progress.label)") }
        return lines.joined(separator: "\n")
    }

    /// Rows about goals and plans also carry what the wearer planned; every row carries body readings.
    static func purposes(_ kind: MomentumKind) -> Set<CoachPurpose> {
        switch kind {
        case .planDeviation, .weeklyTrainingGoal, .milestone, .weightMilestone, .goalCheckIn, .trainingSuggestion, .trainingAdvice, .trainingNote:
            return [.coreBiometrics, .planning]
        default:
            return [.coreBiometrics]
        }
    }
}
