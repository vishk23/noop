import Foundation

/// The rules for the watch's list of sports, shared by both ends so they cannot disagree: which copy of
/// the list wins when the wearer edited it on both devices, and the order the picker shows it in.
public enum WatchSportList {
    /// One edit of the list: the ids and when it was made (nil for a default nobody chose).
    public struct Version: Equatable, Sendable {
        public var ids: [String]
        public var changedAt: Date?
        public init(ids: [String], changedAt: Date?) {
            self.ids = ids
            self.changedAt = changedAt
        }
    }

    /// The newer of two versions. A chosen list beats a default; on a tie the phone's copy wins, since it
    /// is the one both devices end up with.
    public static func resolve(watch: Version?, phone: Version?) -> Version? {
        guard let watch else { return phone }
        guard let phone else { return watch }
        let w = watch.changedAt ?? .distantPast
        let p = phone.changedAt ?? .distantPast
        return w > p ? watch : phone
    }

    /// The picker's order, as Apple's Workout app sorts: the sports used most recently first, then the
    /// rest in list order. Ids the catalogue does not know are dropped, duplicates kept once.
    public static func ordered(_ ids: [String], lastUsed: [String: Date], known: Set<String>) -> [String] {
        var seen = Set<String>()
        let unique = ids.filter { known.contains($0) && seen.insert($0).inserted }
        let position = Dictionary(uniqueKeysWithValues: unique.enumerated().map { ($1, $0) })
        return unique.sorted { a, b in
            switch (lastUsed[a], lastUsed[b]) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return position[a, default: 0] < position[b, default: 0]
            }
        }
    }

    /// The list with one sport added at the top (or kept where it is when already listed).
    public static func adding(_ id: String, to ids: [String]) -> [String] {
        ids.contains(id) ? ids : [id] + ids
    }

    public static func removing(_ id: String, from ids: [String]) -> [String] {
        ids.filter { $0 != id }
    }
}
