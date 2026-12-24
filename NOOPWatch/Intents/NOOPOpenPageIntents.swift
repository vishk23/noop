import AppIntents
import StrandDesign
import StrandWatchLink

// MARK: - Intents that open a page of the watch app
//
// Compiled into the watch app and the complication extension alike, so a Control Center control can run
// them and the system then brings the app forward. The page travels through the app group
// (`WatchDeepLink.storePending`); the app opens it when it becomes active.

private func openPage(_ link: WatchDeepLink) {
    link.storePending(in: UserDefaults(suiteName: WatchScoreSnapshot.appGroupId))
}

struct OpenNOOPWorkoutsIntent: AppIntent {
    static let title: LocalizedStringResource = "Start workout"
    static let description = IntentDescription("Opens the NOOP workout list.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        openPage(.workouts)
        return .result()
    }
}

struct OpenNOOPBreatheIntent: AppIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let description = IntentDescription("Starts a breathing session in NOOP.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        openPage(.breathe(start: true))
        return .result()
    }
}

struct OpenNOOPLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Log"
    static let description = IntentDescription("Opens the NOOP Log page.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        openPage(.log)
        return .result()
    }
}
