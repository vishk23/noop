import Foundation

/// Where a tap on a complication, a Smart Stack card or a Control Center control lands in the watch
/// app. One type for both sides, so the face and the app cannot disagree on a link.
///
/// The URL form is `noopwatch://<page>[/<detail>][?start=1]`.
public enum WatchDeepLink: Equatable, Sendable {
    /// The Today page, optionally pushed to one detail (a `TodayDetail` raw value: "charge", "water").
    case today(detail: String?)
    /// The Log page.
    case log
    /// The workout list.
    case workouts
    /// The Breathe page; `start` begins a session at once.
    case breathe(start: Bool)

    public static let scheme = "noopwatch"

    public var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        switch self {
        case .today(let detail):
            c.host = "today"
            if let detail, !detail.isEmpty { c.path = "/" + detail }
        case .log:
            c.host = "log"
        case .workouts:
            c.host = "workouts"
        case .breathe(let start):
            c.host = "breathe"
            if start { c.queryItems = [URLQueryItem(name: "start", value: "1")] }
        }
        return c.url ?? URL(string: "\(Self.scheme)://today")!
    }

    /// Reads a link; nil for another scheme or an unknown page.
    public init?(url: URL) {
        guard url.scheme == Self.scheme, let host = url.host else { return nil }
        let detail = url.pathComponents.first { $0 != "/" }
        switch host {
        case "today": self = .today(detail: detail)
        case "log": self = .log
        case "workouts": self = .workouts
        case "breathe":
            let start = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "start" }?.value == "1"
            self = .breathe(start: start)
        default: return nil
        }
    }
}

// MARK: - A link handed over through the app group

public extension WatchDeepLink {
    static let pendingKey = "noop.watch.pendingLink"
    static let pendingAtKey = "noop.watch.pendingLinkAt"

    /// Leaves the link for the watch app to open on its next activation. Used by a Control Center
    /// control, which opens the app but cannot pass it a URL of its own.
    func storePending(in defaults: UserDefaults?, now: Date = Date()) {
        defaults?.set(url.absoluteString, forKey: Self.pendingKey)
        defaults?.set(now.timeIntervalSince1970, forKey: Self.pendingAtKey)
    }

    /// The link left by `storePending`, removed as it is read; nil when none or older than `maxAge`,
    /// so a stale tap never moves the app hours later.
    static func takePending(from defaults: UserDefaults?, now: Date = Date(),
                            maxAge: TimeInterval = 60) -> WatchDeepLink? {
        guard let defaults, let string = defaults.string(forKey: pendingKey) else { return nil }
        let at = defaults.double(forKey: pendingAtKey)
        defaults.removeObject(forKey: pendingKey)
        defaults.removeObject(forKey: pendingAtKey)
        guard now.timeIntervalSince1970 - at <= maxAge, let url = URL(string: string) else { return nil }
        return WatchDeepLink(url: url)
    }
}
