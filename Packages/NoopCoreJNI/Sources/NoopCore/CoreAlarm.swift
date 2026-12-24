import Foundation
import StrandAnalytics

/// The strap alarm that follows the phone's own alarm (`PhoneAlarmFollow`), for Android. Kotlin reads the system's
/// next alarm (`AlarmManager.getNextAlarmClock`) and the stored settings; every decision is made here, by the
/// resolver the iPhone calls. Needs no store. Analysis migration required: no.
enum CoreAlarm {
    static func run(_ op: String, _ args: [String: Any]) -> String? {
        func int(_ k: String) -> Int? { (args[k] as? NSNumber)?.intValue }
        let now = int("now") ?? Int(Date().timeIntervalSince1970)
        switch op {
        case "alarm.follow.plan":
            // The strap alarm's next buzz and where its time came from; `fireEpoch` absent when nothing buzzes.
            let plan = PhoneAlarmFollow.plan(enabled: args["enabled"] as? Bool ?? false,
                                             followsPhone: args["followsPhone"] as? Bool ?? false,
                                             phoneAlarmEpoch: int("phoneAlarmEpoch"),
                                             scheduleEpoch: int("scheduleEpoch"), now: now)
            return CoreRead.json(plan)
        case "alarm.follow.remember":
            // The phone alarm to keep after the system named its next alarm; `epoch` absent when there is none.
            struct Wire: Encodable { let epoch: Int? }
            return CoreRead.json(Wire(epoch: PhoneAlarmFollow.remember(
                systemNextEpoch: int("systemNextEpoch"), systemNextIsOwn: args["systemNextIsOwn"] as? Bool ?? false,
                remembered: int("remembered"), now: now)))
        default:
            return nil
        }
    }
}
