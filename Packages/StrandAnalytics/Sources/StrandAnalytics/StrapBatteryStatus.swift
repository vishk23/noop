import Foundation

/// The strap's last known battery level, when it was read and how the strap is linked right now.
///
/// Before this existed the battery page and the strap settings disagreed about one fact: the page knew
/// only the live link and drew an empty battery while disconnected, while the settings kept the strap's
/// last percentage on screen beside "Disconnected" with no time. Neither said when the number was from.
/// Every surface that names the strap's charge now resolves it here, from the live link's reading and
/// the newest stored reading, against one clock the caller passes in.
///
/// Pure and database-free, so Android can reach the same rule through the core.
public struct StrapBatteryStatus: Equatable, Sendable {

    /// How the strap is linked to the phone at this moment.
    public enum Link: Equatable, Sendable {
        case connected
        /// The wearer asked NOOP to look for the strap and it has not answered yet.
        case searching
        case notConnected
    }

    /// When the shown level was read, relative to the caller's clock and calendar.
    public enum Age: Equatable, Sendable {
        /// Within the last two minutes.
        case justNow
        case today
        case yesterday
        case earlier
    }

    /// False while another device (a ring, a chest strap) is the active one. A strap reading must then not
    /// be shown at all: the wearer is looking at a device whose charge this is not.
    public let strapIsActive: Bool
    public let link: Link
    /// The last known level, 0 to 100. Nil when the strap has never reported one.
    public let percent: Double?
    /// When `percent` was read, in Unix seconds. Nil when the level is known but its time is not (a level
    /// the link still holds from before NOOP banked any reading).
    public let readAt: Int?
    /// `readAt` relative to the clock passed in; nil when `readAt` is.
    public let age: Age?
    /// True only while connected and the strap itself says it is charging. A charger seen on an earlier
    /// link says nothing about now.
    public let charging: Bool
    /// The strap's own wrist report on the current link; nil when not connected or nothing was reported.
    public let onWrist: Bool?

    /// Whether a level is known while the strap is connected, so a runtime estimate may sit beside it. The
    /// strap reports every few minutes on a live link, so its level there is current even when the banked
    /// time is some minutes old.
    public var isLive: Bool { link == .connected && percent != nil }

    /// A reading the strap or the store has handed over.
    public struct Reading: Equatable, Sendable {
        public let percent: Double
        public let readAt: Int
        public init(percent: Double, readAt: Int) {
            self.percent = percent
            self.readAt = readAt
        }
    }

    /// Resolve the one status every strap battery readout shows.
    ///
    /// - Parameters:
    ///   - strapIsActive: whether the strap is the active device. False yields a status with no level.
    ///   - link: the link right now.
    ///   - livePercent: the level the live link holds (it outlives a disconnect on purpose).
    ///   - liveReadAt: when the live link banked its newest reading, if it banked one.
    ///   - liveCharging: the strap's charging flag on the current link.
    ///   - stored: the newest reading the store holds for the active strap.
    ///   - wristThisLink: the strap's last wrist report on the current link.
    ///   - now: the caller's clock, Unix seconds. One clock for the level's age and everything beside it.
    ///   - calendar: decides what "today" and "yesterday" are.
    ///
    /// The newer of the live and the stored reading wins. A live level without a time counts only while
    /// connected (it is then the strap's current answer, read now); disconnected, a timed stored reading
    /// is preferred, because a level whose time is unknown cannot say how old it is.
    public static func resolve(strapIsActive: Bool,
                               link: Link,
                               livePercent: Double?,
                               liveReadAt: Int?,
                               liveCharging: Bool?,
                               stored: Reading?,
                               wristThisLink: Bool?,
                               now: Int,
                               calendar: Calendar) -> StrapBatteryStatus {
        guard strapIsActive else {
            return StrapBatteryStatus(strapIsActive: false, link: link, percent: nil, readAt: nil, age: nil,
                                      charging: false, onWrist: nil)
        }
        let connected = link == .connected
        var live: (percent: Double, readAt: Int?)?
        if let livePercent {
            live = (livePercent, liveReadAt ?? (connected ? now : nil))
        }

        let chosen: (percent: Double, readAt: Int?)?
        switch (live, stored) {
        case (nil, nil):
            chosen = nil
        case (let l?, nil):
            chosen = l
        case (nil, let s?):
            chosen = (s.percent, s.readAt)
        case (let l?, let s?):
            if let lt = l.readAt {
                chosen = lt >= s.readAt ? l : (s.percent, s.readAt)
            } else {
                chosen = (s.percent, s.readAt)
            }
        }

        let readAt = chosen?.readAt
        return StrapBatteryStatus(
            strapIsActive: true,
            link: link,
            percent: chosen.map { min(100, max(0, $0.percent)) },
            readAt: readAt,
            age: readAt.map { age(of: $0, now: now, calendar: calendar) },
            charging: connected && liveCharging == true,
            onWrist: connected ? wristThisLink : nil)
    }

    /// How long ago `readAt` was, in the words a wearer uses: just now, today, yesterday or earlier.
    /// A reading stamped in the future (a clock that jumped) counts as just now rather than as "earlier".
    public static func age(of readAt: Int, now: Int, calendar: Calendar) -> Age {
        if now - readAt < 120 { return .justNow }
        let read = Date(timeIntervalSince1970: TimeInterval(readAt))
        let current = Date(timeIntervalSince1970: TimeInterval(now))
        if calendar.isDate(read, inSameDayAs: current) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: current),
           calendar.isDate(read, inSameDayAs: yesterday) { return .yesterday }
        return .earlier
    }
}
