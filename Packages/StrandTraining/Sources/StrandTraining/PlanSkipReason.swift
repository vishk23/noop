import Foundation

/// Why a planned session did not happen, the words every plan offers (L6). The raw values are the coach's own
/// (`PlanProposal.SkipReason`), so a reason reads the same whichever plan the session came from.
public enum PlanSkipReason: String, Codable, CaseIterable, Sendable {
    case noTime, tired, pain, notFeelingIt, ill, travel

    /// Reasons that should soften what comes next rather than push through it.
    public var softens: Bool { self == .pain || self == .ill }
}
