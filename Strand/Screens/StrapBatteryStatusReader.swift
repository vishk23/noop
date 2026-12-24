import SwiftUI
import StrandDesign
import StrandAnalytics

/// Hands its content the one `StrapBatteryStatus` every strap battery readout shows: the battery page,
/// the strap settings and the strap row at the head of Settings.
///
/// It reads the live link and the newest stored reading for the active strap, and resolves both through
/// `StrapBatteryStatus.resolve` against ONE clock: the tick of its own `TimelineView`, which it also hands
/// the content, so a level's "read at" line and anything timed beside it can never be a tick apart.
/// The stored reading is one indexed row, re-read only when the link or the level changes.
struct StrapBatteryStatusReader<Content: View>: View {
    /// When the wearer last asked NOOP to look for the strap. While it is recent and the strap has not
    /// answered, the link reads "searching"; nothing else in the app knows whether a search is running.
    var searchingSince: Date? = nil
    /// How often the clock ticks. A minute is enough for "read at"; the battery page ticks faster so a
    /// finished search stops saying "searching" promptly.
    var tick: TimeInterval = 60
    @ViewBuilder let content: (StrapBatteryStatus, Date) -> Content

    @EnvironmentObject private var live: LiveState
    @EnvironmentObject private var repo: Repository
    @State private var stored: StrapBatteryStatus.Reading?

    /// How long a search the wearer started is described as running.
    static var searchWindow: TimeInterval { 45 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: tick)) { context in
            content(Self.status(live: live, stored: stored, searchingSince: searchingSince, now: context.date),
                    context.date)
        }
        .task(id: reloadKey) {
            guard let row = await repo.latestBattery(), let soc = row.soc else { stored = nil; return }
            stored = StrapBatteryStatus.Reading(percent: soc, readAt: row.ts)
        }
    }

    private var reloadKey: String {
        "\(live.connected)|\(live.activeIsWhoop)|\(live.batteryPct.map { Int($0.rounded()) } ?? -1)"
    }

    /// The resolver call, kept in one place so every surface passes the same inputs.
    static func status(live: LiveState, stored: StrapBatteryStatus.Reading?, searchingSince: Date?,
                       now: Date) -> StrapBatteryStatus {
        let link: StrapBatteryStatus.Link
        if live.connected {
            link = .connected
        } else if let since = searchingSince, now.timeIntervalSince(since) < searchWindow {
            link = .searching
        } else {
            link = .notConnected
        }
        return StrapBatteryStatus.resolve(strapIsActive: live.activeIsWhoop,
                                          link: link,
                                          livePercent: live.batteryPct,
                                          liveReadAt: live.batterySamples.last?.ts,
                                          liveCharging: live.chargingEffective,
                                          stored: stored,
                                          wristThisLink: live.wristEventThisLink,
                                          now: Int(now.timeIntervalSince1970),
                                          calendar: .current)
    }
}

/// The words for a `StrapBatteryStatus`, shared by every surface that shows one.
extension StrapBatteryCopy {

    /// When the level was read, as a sentence part: "Read just now", "Read at 14:02",
    /// "Read yesterday at 22:10", "Read on 3 Dec at 22:10". Nil when the time is not known.
    static func readText(_ status: StrapBatteryStatus) -> String? {
        guard let readAt = status.readAt, let age = status.age else { return nil }
        let time = AppClock.hourMinute(unix: readAt)
        switch age {
        case .justNow:
            return String(localized: "Read just now")
        case .today:
            return String(format: String(localized: "Read at %@"), locale: AppLanguage.activeLocale, time)
        case .yesterday:
            return String(format: String(localized: "Read yesterday at %@"), locale: AppLanguage.activeLocale, time)
        case .earlier:
            return String(format: String(localized: "Read on %1$@ at %2$@"), locale: AppLanguage.activeLocale,
                          dayText(readAt), time)
        }
    }

    /// The same moment in as few characters as a pill allows: "14:02", "yesterday", "3 Dec".
    /// Nil for a reading from just now, where a time would only repeat what the connection already says.
    static func readStamp(_ status: StrapBatteryStatus) -> String? {
        guard let readAt = status.readAt, let age = status.age else { return nil }
        switch age {
        case .justNow: return nil
        case .today: return AppClock.hourMinute(unix: readAt)
        case .yesterday: return String(localized: "yesterday")
        case .earlier: return dayText(readAt)
        }
    }

    /// The link in words.
    static func linkText(_ link: StrapBatteryStatus.Link) -> String {
        switch link {
        case .connected: return String(localized: "Connected")
        case .searching: return String(localized: "Searching")
        case .notConnected: return String(localized: "Not connected")
        }
    }

    /// One line for a compact row: "68%" while connected, "Not connected · last 68%, 14:02" (or ", yesterday")
    /// otherwise.
    static func summary(_ status: StrapBatteryStatus) -> String {
        guard status.strapIsActive, let pct = status.percent else { return linkText(status.link) }
        let level = percentText(pct)
        if status.isLive { return level }
        if let stamp = readStamp(status) {
            return String(format: String(localized: "%1$@ · last %2$@, %3$@"), locale: AppLanguage.activeLocale,
                          linkText(status.link), level, stamp)
        }
        return String(format: String(localized: "%1$@ · last %2$@"), locale: AppLanguage.activeLocale,
                      linkText(status.link), level)
    }

    private static func dayText(_ unix: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(unix))
            .formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.activeLocale))
    }
}

/// The strap settings' battery pill, beside the connection pill. While connected it is the live level in
/// its band colour; otherwise the last known level with when it was read, in a quiet tone, so a number
/// from yesterday never reads like a current one.
struct StrapBatteryPill: View {
    var body: some View {
        StrapBatteryStatusReader { status, _ in
            if status.strapIsActive, let pct = status.percent {
                let whole = Int(pct.rounded())
                if status.isLive {
                    StatePill(status.charging ? "Battery \(whole)% · Charging" : "Battery \(whole)%",
                              tone: StrapBatteryDisplayState.tone(pct), showsDot: false)
                } else if let stamp = StrapBatteryCopy.readStamp(status) {
                    StatePill("Battery \(whole)% · \(stamp)", tone: .neutral, showsDot: false)
                } else {
                    StatePill("Battery \(whole)%", tone: .neutral, showsDot: false)
                }
            }
        }
    }
}
