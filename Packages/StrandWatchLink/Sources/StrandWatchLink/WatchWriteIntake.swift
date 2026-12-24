import Foundation

/// The phone's order for one entry from the watch: store it, then remember its id, then acknowledge it.
///
/// An acknowledged entry leaves the watch's outbox for good, so an ack is a promise that the entry is in
/// the phone's store. A write that did not get there (no store open yet, a refused database write) is
/// neither remembered nor acknowledged; the watch sends it again after its retry pause and the next
/// delivery may write. An id already remembered is acknowledged again but not written again, so a retry
/// after a lost ack stays idempotent.
///
/// The trade: the id is remembered only after `store` returns, so a write can reach the store and the
/// process end before the id is recorded. The watch then sends the entry again and `store` runs again for
/// it. The intake cannot close that gap (recording first would drop an entry whose write then failed), so
/// every `store` must itself be idempotent by the entry id; the phone's writers are (`WatchWriteApplier`).
///
/// Main-actor isolated so the check, the wait for the store and the bookkeeping run in one place: a second
/// delivery of an entry whose first delivery is still waiting on the store writes nothing and is not
/// acknowledged (`inProgress`); the first delivery's ack settles both on the watch.
@MainActor
public final class WatchWriteIntake {
    public enum Outcome: Equatable, Sendable {
        /// Written now.
        case applied
        /// Written before; acknowledged again, nothing written.
        case duplicate
        /// Refused for good (implausible, unsupported); acknowledged as a rejection so the watch drops it.
        case rejected(String)
        /// The write did not reach the store; not acknowledged, so the watch sends it again.
        case notStored
        /// Another delivery of the same entry is still writing; that one answers.
        case inProgress

        /// Whether the ack answers this entry at all (as applied or as rejected).
        public var acknowledges: Bool {
            switch self {
            case .applied, .duplicate, .rejected: return true
            case .notStored, .inProgress: return false
            }
        }
    }

    public private(set) var registry: WatchAppliedWriteRegistry
    private var writing: Set<UUID> = []
    private let persist: (WatchAppliedWriteRegistry) -> Void

    /// `persist` is called with the registry after every newly remembered id.
    public init(registry: WatchAppliedWriteRegistry, persist: @escaping (WatchAppliedWriteRegistry) -> Void) {
        self.registry = registry
        self.persist = persist
    }

    /// The newest stored ids, for the bundle's `appliedWriteIds`.
    public var recentIds: [UUID] { registry.recent() }

    /// Runs `store` for the entry `id` unless it was stored before or is being stored, and remembers the id
    /// only when `store` reports that the entry is in the store.
    public func apply(_ id: UUID, now: Date, store: () async -> Bool) async -> Outcome {
        if registry.contains(id) { return .duplicate }
        guard writing.insert(id).inserted else { return .inProgress }
        let stored = await store()
        writing.remove(id)
        guard stored else { return .notStored }
        registry.record(id, at: now)
        persist(registry)
        return .applied
    }
}

extension WatchAck {
    /// Adds one entry's answer: applied and duplicate as applied, a rejection with its reason, and nothing
    /// for an entry that was not stored, so the watch keeps it for the next delivery.
    public mutating func add(_ outcome: WatchWriteIntake.Outcome, for id: UUID) {
        switch outcome {
        case .applied, .duplicate: applied.append(id)
        case .rejected(let reason): rejected.append(Rejection(id: id, reason: reason))
        case .notStored, .inProgress: break
        }
    }
}
