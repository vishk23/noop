#if os(iOS)
import Foundation
import StrandWatchLink

/// The phone's store for how workouts run on the watch (Settings › Apple Watch). The bridge copies the
/// current values into every state bundle; a change posts `changedNotification` so the watch gets it at
/// once rather than at the next routine push.
enum WatchWorkoutPrefs {
    static let startPageKey = "noop.watch.startPage"
    static let zoneAlertsKey = "noop.watch.zoneAlerts"
    static let splitAlertsKey = "noop.watch.splitAlerts"
    static let showsZonesKey = "noop.watch.showsZones"
    /// The sports in the watch's workout picker, by sport label, and when the wearer last changed them.
    static let sportIdsKey = "noop.watch.sportIds"
    static let sportListChangedAtKey = "noop.watch.sportListChangedAt"
    static let changedNotification = Notification.Name("noop.watch.workoutPrefsChanged")

    /// The stored values, each falling back to the watch's default while never set.
    static func current(_ defaults: UserDefaults = .standard) -> WatchWorkoutSettings {
        let standard = WatchWorkoutSettings.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        return WatchWorkoutSettings(
            startPage: defaults.string(forKey: startPageKey).flatMap(WatchWorkoutSettings.StartPage.init(rawValue:))
                ?? standard.startPage,
            zoneAlerts: bool(zoneAlertsKey, standard.zoneAlerts),
            splitAlerts: bool(splitAlertsKey, standard.splitAlerts),
            showsZones: bool(showsZonesKey, standard.showsZones),
            sportIds: sportIds(defaults),
            sportListChangedAt: defaults.object(forKey: sportListChangedAtKey) as? Date)
    }

    /// The picker's sports: the wearer's list, or the default ten while never changed.
    static func sportIds(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: sportIdsKey) ?? WatchTrainingPackBuilder.defaultSportIds
    }

    /// Stores a changed list, unless a newer change already arrived (an edit on the watch and one on the
    /// phone can cross), and tells the bridge so the watch gets it at once. True when stored.
    @discardableResult
    static func setSportIds(_ ids: [String], at date: Date, defaults: UserDefaults = .standard) -> Bool {
        if let stored = defaults.object(forKey: sportListChangedAtKey) as? Date, stored > date { return false }
        defaults.set(ids, forKey: sportIdsKey)
        defaults.set(date, forKey: sportListChangedAtKey)
        NotificationCenter.default.post(name: changedNotification, object: nil)
        return true
    }
}
#endif
