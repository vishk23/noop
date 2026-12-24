import Foundation

/// Records recent, user-facing local alerts in the app's one message list (`AppMessages.swift`) without coupling
/// the alert engines to SwiftUI.
/// This is intentionally separate from scheduled reminders: only an event that actually happened calls
/// this bridge. A denied system-notification permission therefore hides the banner, never the local log.
enum AlertInbox {
    enum Kind: String {
        case batteryLow = "battery-low"
        case batteryRuntime = "battery-runtime"
        case batteryFull = "battery-full"
        case batteryCritical = "battery-critical"
        case batteryBedtime = "battery-bedtime"
        case illness = "illness"
        case inactivity = "inactivity"
        case smartAlarm = "smart-alarm"
        /// A weekly or monthly goal reached, and a finished week ready to review (goals plan §8a.2).
        case goalAchieved = "goal-achieved"
        case goalReview = "goal-review"
        /// The backups sit in NOOP's own folder, which iOS deletes with the app.
        case backupDeviceOnly = "backup-device-only"
        /// Backups into the folder failed twice in a row (`BackupChecks.noteRun`).
        case backupFailing = "backup-failing"

        /// The kind in the app's one message list (`AppMessages.swift`), which owns the lifetime and the place a
        /// message leads to; the raw values are the same.
        var messageKind: AppMessageKind { AppMessageKind(rawValue: rawValue) ?? .inactivity }
    }

    /// Safe from the BLE and notification callbacks, which do not all run on the main actor. Writes the app's
    /// one message list, which the bell counts and the inbox shows under "Messages".
    static func post(_ kind: Kind, title: String, message: String, now: Date = Date()) {
        Task { @MainActor in
            UpdateStore.shared.postMessage(kind.messageKind, title: title, body: message, now: now)
        }
    }
}
