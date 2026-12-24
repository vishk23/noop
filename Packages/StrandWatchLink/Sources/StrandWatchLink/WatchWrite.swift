import Foundation

/// One entry the wearer made on the watch, for the phone to store. Every write carries its own id, so the
/// phone applies it exactly once however often it arrives, and the local day it belongs to on the watch.
public struct WatchWrite: Codable, Equatable, Sendable, Identifiable {
    public static let kind = "write"

    public enum Kind: Codable, Equatable, Sendable {
        case hydration(ml: Double)
        case caffeine(drinkId: String?, mg: Double)
        case journal(questionId: String, yes: Bool?, value: Double?)
        case mood(value: Int)
        case activityStatus(id: String)
        case weight(kg: Double)
        case breath(protocolId: String, seconds: Double, start: Date)
        /// A spoken sentence the watch could not read with confidence; the phone parses it (with the
        /// coach when the wearer allows) and answers with a proposal in the ack, never by saving it.
        case rawUtterance(text: String, locale: String)
        /// The wearer added or removed a sport in the watch's workout picker: the whole list, by sport id.
        case sportList(ids: [String])
    }

    public var id: UUID
    /// The watch's local day (yyyy-MM-dd) when the wearer made the entry.
    public var day: String
    public var loggedAt: Date
    public var kind: Kind
    /// "tap", "crown", "voice", "siri".
    public var source: String

    public init(id: UUID = UUID(), day: String, loggedAt: Date, kind: Kind, source: String = "tap") {
        self.id = id
        self.day = day
        self.loggedAt = loggedAt
        self.kind = kind
        self.source = source
    }

    /// yyyy-MM-dd in the given calendar's time zone.
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Plausibility limits, checked on both ends so a slip of the crown is not stored.
    public var isPlausible: Bool {
        switch kind {
        case .hydration(let ml): return ml > 0 && ml <= 5_000
        case .caffeine(_, let mg): return mg > 0 && mg <= 1_000
        case .journal(let q, let yes, let value): return !q.isEmpty && (yes != nil || value != nil)
        case .mood(let v): return (1...5).contains(v)
        case .activityStatus(let id): return !id.isEmpty
        case .weight(let kg): return kg >= 20 && kg <= 400
        case .breath(let p, let s, _): return !p.isEmpty && s > 0 && s <= 4 * 3600
        case .rawUtterance(let text, _): return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .sportList(let ids): return ids.count <= 200 && !ids.contains(where: \.isEmpty)
        }
    }
}

/// The phone's answer to writes: which it stored, which it refused, and proposals for spoken sentences.
public struct WatchAck: Codable, Equatable, Sendable {
    public static let kind = "ack"

    public struct Rejection: Codable, Equatable, Sendable {
        public var id: UUID
        /// "implausible", "unsupported", "duplicateDay", ...
        public var reason: String
        public init(id: UUID, reason: String) {
            self.id = id
            self.reason = reason
        }
    }

    /// The phone's reading of a raw utterance: one or more writes the wearer confirms on the watch.
    public struct UtteranceProposal: Codable, Equatable, Sendable {
        public var utteranceId: UUID
        public var proposals: [WatchWrite]
        public init(utteranceId: UUID, proposals: [WatchWrite]) {
            self.utteranceId = utteranceId
            self.proposals = proposals
        }
    }

    public var applied: [UUID]
    public var rejected: [Rejection]
    public var utteranceProposals: [UtteranceProposal]

    public init(applied: [UUID] = [], rejected: [Rejection] = [], utteranceProposals: [UtteranceProposal] = []) {
        self.applied = applied
        self.rejected = rejected
        self.utteranceProposals = utteranceProposals
    }

    /// Every id this ack settles.
    public var settledIds: Set<UUID> {
        Set(applied).union(rejected.map(\.id)).union(utteranceProposals.map(\.utteranceId))
    }
}
