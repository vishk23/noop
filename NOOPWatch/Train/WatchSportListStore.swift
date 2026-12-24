import Foundation
import Observation
import StrandWatchLink

// MARK: - WatchSportListStore — the sports in the workout picker
//
// The wearer's own list, as in Apple's Workout app: the sports used last come first, "Add workout" puts
// any other sport on it and the edit page takes one off. The list is edited on the watch or on the
// phone (Settings › Apple Watch); an edit here is kept locally at once and sent to the phone as a
// `WatchWrite.sportList`, and the newer of the two copies wins (`WatchSportList.resolve`). When the
// sports were last used is the watch's own record: it is what the wearer just did on the wrist.
@Observable
final class WatchSportListStore {
    static let shared = WatchSportListStore()

    private static let idsKey = "noop.watch.sportList.ids"
    private static let changedAtKey = "noop.watch.sportList.changedAt"
    private static let lastUsedKey = "noop.watch.sportList.lastUsed"

    @ObservationIgnored private let defaults: UserDefaults
    private var localIds: [String]?
    private var localChangedAt: Date?
    private var lastUsed: [String: Date]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        localIds = defaults.stringArray(forKey: Self.idsKey)
        localChangedAt = defaults.object(forKey: Self.changedAtKey) as? Date
        let stamps = defaults.dictionary(forKey: Self.lastUsedKey) as? [String: Double] ?? [:]
        lastUsed = stamps.mapValues(Date.init(timeIntervalSince1970:))
    }

    /// Every sport the watch can record: the phone's catalogue, or the built-in few before it sent one.
    func catalogue(_ link: WatchLink) -> [WatchCardioSport] {
        WatchCardioSport.available(pack: link.trainingPack)
    }

    /// The listed sports, most recently used first.
    func sports(_ link: WatchLink) -> [WatchCardioSport] {
        let all = catalogue(link)
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = listedIds(link) ?? all.map(\.id)
        return WatchSportList.ordered(ids, lastUsed: lastUsed, known: Set(byId.keys)).compactMap { byId[$0] }
    }

    /// The sports not listed yet, by name.
    func addable(_ link: WatchLink) -> [WatchCardioSport] {
        let listed = Set(sports(link).map(\.id))
        return catalogue(link).filter { !listed.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func add(_ sport: WatchCardioSport, link: WatchLink) {
        let ids = listedIds(link) ?? catalogue(link).map(\.id)
        save(WatchSportList.adding(sport.id, to: ids), link: link)
    }

    func remove(_ sport: WatchCardioSport, link: WatchLink) {
        let ids = listedIds(link) ?? catalogue(link).map(\.id)
        save(WatchSportList.removing(sport.id, from: ids), link: link)
    }

    /// A sport was started: it moves to the top of the list.
    func markUsed(_ sportId: String, at date: Date = Date()) {
        lastUsed[sportId] = date
        defaults.set(lastUsed.mapValues(\.timeIntervalSince1970), forKey: Self.lastUsedKey)
    }

    private func listedIds(_ link: WatchLink) -> [String]? {
        let settings = link.bundle?.workoutSettings
        let phone = settings?.sportIds.map { WatchSportList.Version(ids: $0, changedAt: settings?.sportListChangedAt) }
        let watch = localIds.map { WatchSportList.Version(ids: $0, changedAt: localChangedAt) }
        return WatchSportList.resolve(watch: watch, phone: phone)?.ids
    }

    private func save(_ ids: [String], link: WatchLink) {
        let now = Date()
        localIds = ids
        localChangedAt = now
        defaults.set(ids, forKey: Self.idsKey)
        defaults.set(now, forKey: Self.changedAtKey)
        link.log(.sportList(ids: ids))
    }
}
