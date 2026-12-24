import Foundation

/// Where the outbox keeps its entries between launches. The watch backs it with a JSON file; tests use
/// memory.
public protocol WatchOutboxStorage: AnyObject {
    func load() -> Data?
    func save(_ data: Data)
}

public final class InMemoryOutboxStorage: WatchOutboxStorage {
    public var data: Data?
    public init(data: Data? = nil) { self.data = data }
    public func load() -> Data? { data }
    public func save(_ data: Data) { self.data = data }
}

/// A JSON file in the app's own container.
public final class FileOutboxStorage: WatchOutboxStorage {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() -> Data? { try? Data(contentsOf: url) }
    public func save(_ data: Data) { try? data.write(to: url, options: .atomic) }
}

/// The watch's queue of writes the phone has not confirmed yet. A write stays until an ack settles it;
/// `due(now:)` hands back the ones to send again, with a growing pause so a phone that is away is not
/// flooded. WatchConnectivity's own `transferUserInfo` queue already survives restarts; this outbox is the
/// second line for the case where the system drops a transfer, and the source of the watch's own
/// "waiting for iPhone" readout.
public final class WatchOutbox {
    public struct Entry: Codable, Equatable, Sendable {
        public var write: WatchWrite
        public var attempts: Int
        public var lastSent: Date?
        public init(write: WatchWrite, attempts: Int = 0, lastSent: Date? = nil) {
            self.write = write
            self.attempts = attempts
            self.lastSent = lastSent
        }
    }

    private let storage: WatchOutboxStorage
    public private(set) var entries: [Entry]

    /// Retry pauses: 1 min, 5 min, 15 min, then every hour.
    public static let retryDelays: [TimeInterval] = [60, 300, 900, 3600]

    public init(storage: WatchOutboxStorage) {
        self.storage = storage
        if let data = storage.load(), let decoded = try? WatchLinkCoder.decoder().decode([Entry].self, from: data) {
            entries = decoded
        } else {
            entries = []
        }
    }

    public var pending: [WatchWrite] { entries.map(\.write) }
    public var isEmpty: Bool { entries.isEmpty }

    /// Adds a write; a second enqueue of the same id is ignored.
    public func enqueue(_ write: WatchWrite) {
        guard !entries.contains(where: { $0.write.id == write.id }) else { return }
        entries.append(Entry(write: write))
        persist()
    }

    /// The writes to send now: never sent, or whose retry pause has passed. Marks them sent at `now`.
    public func due(now: Date) -> [WatchWrite] {
        var out: [WatchWrite] = []
        for i in entries.indices {
            let e = entries[i]
            let ready: Bool
            if let last = e.lastSent {
                let delay = Self.retryDelays[min(max(e.attempts - 1, 0), Self.retryDelays.count - 1)]
                ready = now.timeIntervalSince(last) >= delay
            } else {
                ready = true
            }
            if ready {
                entries[i].attempts += 1
                entries[i].lastSent = now
                out.append(e.write)
            }
        }
        if !out.isEmpty { persist() }
        return out
    }

    /// Removes every write the ack settles. Returns the removed writes.
    @discardableResult
    public func settle(_ ack: WatchAck) -> [WatchWrite] { settle(ids: ack.settledIds) }

    @discardableResult
    public func settle(ids: Set<UUID>) -> [WatchWrite] {
        let removed = entries.filter { ids.contains($0.write.id) }.map(\.write)
        guard !removed.isEmpty else { return [] }
        entries.removeAll { ids.contains($0.write.id) }
        persist()
        return removed
    }

    private func persist() {
        if let data = try? WatchLinkCoder.encoder().encode(entries) { storage.save(data) }
    }
}

/// What the watch shows for its own unconfirmed writes on top of the phone's last bundle, so an entry
/// counts at once and is never counted twice: a write drops out of the overlay the moment the bundle
/// lists it as applied (the bundle's own total then already contains it) or an ack settles it.
public struct WatchOptimisticLedger: Codable, Equatable, Sendable {
    public private(set) var writes: [WatchWrite]

    public init(writes: [WatchWrite] = []) { self.writes = writes }

    public mutating func add(_ write: WatchWrite) {
        guard !writes.contains(where: { $0.id == write.id }) else { return }
        writes.append(write)
    }

    /// Drops what the bundle already contains and what belongs to another day than the bundle's.
    public mutating func reconcile(with bundle: WatchStateBundle) {
        let applied = Set(bundle.appliedWriteIds)
        writes.removeAll { applied.contains($0.id) || $0.day < bundle.day }
    }

    public mutating func settle(ids: Set<UUID>) { writes.removeAll { ids.contains($0.id) } }

    /// Water for `day`: the bundle's total plus unconfirmed entries of that day.
    public func hydrationMl(bundle: WatchStateBundle?, day: String) -> Double {
        let base = bundle?.hydration.flatMap { $0.day == day ? $0.totalMl : nil } ?? 0
        return base + writes.reduce(0) { sum, w in
            if w.day == day, case .hydration(let ml) = w.kind { return sum + ml }
            return sum
        }
    }

    /// Caffeine for `day`, the same way.
    public func caffeineMg(bundle: WatchStateBundle?, day: String) -> Double {
        let base = bundle?.caffeine.flatMap { $0.day == day ? $0.totalMg : nil } ?? 0
        return base + writes.reduce(0) { sum, w in
            if w.day == day, case .caffeine(_, let mg) = w.kind { return sum + mg }
            return sum
        }
    }

    /// The newest unconfirmed mood of `day`, else the bundle's.
    public func mood(bundle: WatchStateBundle?, day: String) -> Int? {
        for w in writes.reversed() where w.day == day {
            if case .mood(let v) = w.kind { return v }
        }
        return bundle?.day == day ? bundle?.mood : nil
    }

    public func activityStatusId(bundle: WatchStateBundle?, day: String) -> String? {
        for w in writes.reversed() where w.day == day {
            if case .activityStatus(let id) = w.kind { return id }
        }
        return bundle?.day == day ? bundle?.activityStatusId : nil
    }

    public var isWaiting: Bool { !writes.isEmpty }
}

/// The phone's memory of write ids it has stored, so a write delivered twice (a retry after a lost ack)
/// is acknowledged again but stored once. Ids older than `retention` are forgotten.
public struct WatchAppliedWriteRegistry: Codable, Equatable, Sendable {
    public static let retention: TimeInterval = 30 * 86_400
    public private(set) var applied: [UUID: Date]

    public init(applied: [UUID: Date] = [:]) { self.applied = applied }

    public func contains(_ id: UUID) -> Bool { applied[id] != nil }

    /// Records the id; false when it was already there (the caller then skips storing).
    @discardableResult
    public mutating func record(_ id: UUID, at now: Date) -> Bool {
        prune(now: now)
        if applied[id] != nil { return false }
        applied[id] = now
        return true
    }

    public mutating func prune(now: Date) {
        applied = applied.filter { now.timeIntervalSince($0.value) < Self.retention }
    }

    /// The newest ids, for the bundle's `appliedWriteIds`.
    public func recent(limit: Int = 200) -> [UUID] {
        applied.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
    }
}
