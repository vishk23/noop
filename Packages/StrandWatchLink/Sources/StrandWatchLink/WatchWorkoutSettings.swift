import Foundation

/// How workouts run on the watch, set on the phone (Settings › Apple Watch) and carried in the state
/// bundle. The watch edits only the sport list (sent back as a `WatchWrite.sportList`); without a bundle it
/// uses `standard`.
///
/// Every switch is opt-in where it buzzes the wrist: someone who just trains feels nothing they did not
/// ask for.
public struct WatchWorkoutSettings: Codable, Equatable, Sendable {
    /// The page the watch app opens on.
    public enum StartPage: String, Codable, Sendable, CaseIterable {
        /// The workout list, as Apple's Workout app opens.
        case workouts
        /// The day's scores.
        case today
    }

    public var startPage: StartPage
    /// A tap on the wrist when the heart rate moves into another zone. Off unless chosen.
    public var zoneAlerts: Bool
    /// A tap and a short card at each kilometre (or mile) with that split's time.
    public var splitAlerts: Bool
    /// Whether the zone view is among the workout views at all.
    public var showsZones: Bool
    /// The sports listed in the watch's workout picker, by the training pack's sport id. Nil before the
    /// phone knows any (the watch then lists every sport it has).
    public var sportIds: [String]?
    /// When the wearer last changed that list, on either device. Nil while it is the phone's default.
    public var sportListChangedAt: Date?

    public init(startPage: StartPage = .workouts, zoneAlerts: Bool = false, splitAlerts: Bool = true,
                showsZones: Bool = true, sportIds: [String]? = nil, sportListChangedAt: Date? = nil) {
        self.startPage = startPage
        self.zoneAlerts = zoneAlerts
        self.splitAlerts = splitAlerts
        self.showsZones = showsZones
        self.sportIds = sportIds
        self.sportListChangedAt = sportListChangedAt
    }

    public static let standard = WatchWorkoutSettings()

    private enum CodingKeys: String, CodingKey {
        case startPage, zoneAlerts, splitAlerts, showsZones, sportIds, sportListChangedAt
    }

    /// Tolerant of a phone that is older or newer than the watch: a missing or unknown value falls back
    /// to its default rather than dropping the whole bundle.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let standard = WatchWorkoutSettings.standard
        startPage = (try? c.decodeIfPresent(StartPage.self, forKey: .startPage)) ?? standard.startPage
        zoneAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .zoneAlerts)) ?? standard.zoneAlerts
        splitAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .splitAlerts)) ?? standard.splitAlerts
        showsZones = (try? c.decodeIfPresent(Bool.self, forKey: .showsZones)) ?? standard.showsZones
        sportIds = try? c.decodeIfPresent([String].self, forKey: .sportIds)
        sportListChangedAt = try? c.decodeIfPresent(Date.self, forKey: .sportListChangedAt)
    }
}
