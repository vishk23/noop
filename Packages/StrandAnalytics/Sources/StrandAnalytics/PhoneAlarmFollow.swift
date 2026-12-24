import Foundation

/// The strap alarm that follows the phone's own alarm, so the wearer sets one alarm instead of two.
///
/// Every decision of the feature lives here, for both phones; the platforms only read the system alarm and call
/// these functions (Android through `NoopCoreJNI` op `alarm.follow.*`, Apple directly):
///
/// - **Which time wins.** With "use the phone's alarm" on, the phone alarm REPLACES the wearer's own strap
///   schedule; it is not merged with it. Two sources feeding one strap slot is how the Alarms screen once ended up
///   with two "Wake time" pickers of which only one woke anybody (#2353).
/// - **No phone alarm means no strap alarm.** When the phone has no alarm ahead (the wearer deleted it to sleep
///   in), the strap stays quiet rather than falling back to the own schedule: a strap buzzing on the one morning
///   the wearer switched the phone alarm off would undo exactly what they asked for. The own schedule is kept and
///   comes back the moment the setting is switched off.
/// - **The time maps one to one.** The strap alarm is a single instant with no smart window (Apple retired its
///   unused window key; Android's wake window belongs to NOOP's own phone alarm, which is never followed), so the
///   strap buzzes AT the phone alarm's time.
/// - **A horizon.** A phone alarm further out than `horizonSeconds` is not armed; the strap holds one wake at a
///   time, and arming it a fortnight ahead would leave the nearer mornings empty if the readout is stale.
///
/// Pure: every function takes its clock. Analysis migration required: no.
public enum PhoneAlarmFollow {

    /// How far ahead a phone alarm may lie and still be armed on the strap: one week, the reach of the own
    /// schedule's weekday scan.
    public static let horizonSeconds = 7 * 86_400

    /// Where the strap alarm's time came from, for the one line that says so on screen.
    public enum Source: String, Codable, Sendable, Equatable {
        /// The wearer's own wake schedule in NOOP.
        case schedule
        /// The phone's own alarm.
        case phone
    }

    /// The strap alarm to arm: its instant (epoch seconds), or nil when nothing should buzz, and its source.
    public struct Plan: Equatable, Sendable, Codable {
        public let fireEpoch: Int?
        public let source: Source

        public init(fireEpoch: Int?, source: Source) {
            self.fireEpoch = fireEpoch
            self.source = source
        }
    }

    /// The phone alarm epoch if it can be armed as of `now`: strictly ahead and within the horizon.
    public static func usable(_ epoch: Int?, now: Int) -> Int? {
        guard let epoch, epoch > now, epoch <= now + horizonSeconds else { return nil }
        return epoch
    }

    /// The one resolver for the strap alarm's next buzz, for arming and for every screen that states it.
    ///
    /// - `enabled`: the strap alarm switch. Off means nothing buzzes, whatever the source.
    /// - `followsPhone`: the "use the phone's alarm" setting.
    /// - `phoneAlarmEpoch`: the phone's next alarm as the platform last read it (NOOP's own alarms already left
    ///   out, see `remember`), nil when there is none.
    /// - `scheduleEpoch`: the next buzz of the wearer's own schedule, nil when it has none.
    public static func plan(enabled: Bool, followsPhone: Bool, phoneAlarmEpoch: Int?,
                            scheduleEpoch: Int?, now: Int) -> Plan {
        let source: Source = followsPhone ? .phone : .schedule
        guard enabled else { return Plan(fireEpoch: nil, source: source) }
        if followsPhone { return Plan(fireEpoch: usable(phoneAlarmEpoch, now: now), source: .phone) }
        guard let scheduleEpoch, scheduleEpoch > now else { return Plan(fireEpoch: nil, source: .schedule) }
        return Plan(fireEpoch: scheduleEpoch, source: .schedule)
    }

    /// The phone alarm to remember after the system reported its next alarm (Android `getNextAlarmClock`).
    ///
    /// The system names only the NEXT alarm of any app, NOOP's own phone wake included, and NOOP must never follow
    /// itself (its own alarm would arm the strap, which re-arms nothing, but the wearer's real alarm would be lost
    /// behind it). So:
    /// - nothing reported: there is no alarm at all, so nothing is remembered;
    /// - another app's alarm: that one;
    /// - NOOP's own alarm: the alarm remembered before, if it is still ahead and not earlier than NOOP's own (it
    ///   would be the next one otherwise, so an earlier remembered alarm has been deleted since).
    public static func remember(systemNextEpoch: Int?, systemNextIsOwn: Bool, remembered: Int?, now: Int) -> Int? {
        guard let systemNextEpoch, systemNextEpoch > now else { return nil }
        guard systemNextIsOwn else { return systemNextEpoch }
        guard let remembered, remembered > now, remembered >= systemNextEpoch else { return nil }
        return remembered
    }

    /// The instant a time handed over by a Shortcut means (the Apple route: an automation passes the time of the
    /// phone alarm it read).
    ///
    /// Shortcuts hands an alarm's time as a date that may carry today's date even when that moment has passed.
    /// A date strictly ahead and within the horizon is taken as it is; any other is read as a time of day, and the
    /// next occurrence of that hour and minute after `now` is meant ("06:30" given at 22:00 is tomorrow 06:30).
    public static func epoch(forShortcutTime time: Date, now: Date, calendar: Calendar = .current) -> Int? {
        let given = Int(time.timeIntervalSince1970.rounded(.down))
        let nowS = Int(now.timeIntervalSince1970.rounded(.down))
        if let direct = usable(given, now: nowS) { return direct }
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        guard let hour = parts.hour, let minute = parts.minute,
              let next = calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0),
                                           matchingPolicy: .nextTime) else { return nil }
        return usable(Int(next.timeIntervalSince1970), now: nowS)
    }
}
