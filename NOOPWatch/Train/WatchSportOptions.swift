import Foundation
import Observation
import StrandWatchLink

// MARK: - Per-sport workout options
//
// What Apple's Workout app keeps behind the four corners of each workout: which views the session
// shows, the goal, the alerts and whether the media page is there. Each sport remembers its own choice
// on the watch; until the wearer picks one, it follows Settings › Apple Watch on the phone.

/// A goal for one session.
enum WatchWorkoutGoal: Codable, Equatable, Hashable {
    case open
    case time(minutes: Int)
    case distance(meters: Double)
    case energy(kcal: Int)

    /// 0...1 of the way, nil for an open session.
    func progress(elapsed: TimeInterval, meters: Double?, kcal: Int?) -> Double? {
        switch self {
        case .open: return nil
        case .time(let minutes): return min(1, elapsed / Double(minutes * 60))
        case .distance(let target): return min(1, (meters ?? 0) / target)
        case .energy(let target): return min(1, Double(kcal ?? 0) / Double(target))
        }
    }

    /// The goal in a few words: "30 min", "5 km", "400 kcal".
    var label: String {
        switch self {
        case .open: return String(localized: "Open")
        case .time(let minutes): return String(localized: "\(minutes) min")
        case .distance(let meters):
            return "\(WatchTrainFormat.distanceValue(meters)) \(WatchTrainFormat.distanceUnit)"
        case .energy(let kcal): return String(localized: "\(kcal) kcal")
        }
    }

    var symbol: String {
        switch self {
        case .open: return "infinity"
        case .time: return "timer"
        case .distance: return "point.topleft.down.to.point.bottomright.curvepath"
        case .energy: return "flame.fill"
        }
    }
}

/// The wearer's own choices for one sport; nil follows the phone's setting.
struct WatchSportOptions: Codable, Equatable {
    var showsZones: Bool?
    var showsPace: Bool?
    var zoneAlerts: Bool?
    var splitAlerts: Bool?
    var showsMedia: Bool?
    var goal: WatchWorkoutGoal?

    /// Every choice made, falling back to the phone's settings.
    struct Resolved: Equatable {
        var showsZones: Bool
        var showsPace: Bool
        var zoneAlerts: Bool
        var splitAlerts: Bool
        var showsMedia: Bool
        var goal: WatchWorkoutGoal
    }

    func resolved(_ settings: WatchWorkoutSettings) -> Resolved {
        Resolved(showsZones: showsZones ?? settings.showsZones, showsPace: showsPace ?? true,
                 zoneAlerts: zoneAlerts ?? settings.zoneAlerts, splitAlerts: splitAlerts ?? settings.splitAlerts,
                 showsMedia: showsMedia ?? true, goal: goal ?? .open)
    }
}

@Observable
final class WatchSportOptionsStore {
    static let shared = WatchSportOptionsStore()
    private static let key = "noop.watch.sportOptions"

    @ObservationIgnored private let defaults: UserDefaults
    private var all: [String: WatchSportOptions]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        all = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: WatchSportOptions].self, from: $0) } ?? [:]
    }

    /// The options a session of this sport runs with.
    func resolved(for sportId: String?, settings: WatchWorkoutSettings = WatchLink.shared.workoutSettings)
        -> WatchSportOptions.Resolved {
        (sportId.flatMap { all[$0] } ?? WatchSportOptions()).resolved(settings)
    }

    func update(_ sportId: String, _ change: (inout WatchSportOptions) -> Void) {
        var options = all[sportId] ?? WatchSportOptions()
        change(&options)
        all[sportId] = options
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) }
    }
}
