import Foundation

/// Whether Apple Health may be called connected, and whether the wearer has to be asked.
///
/// HealthKit never says which reads were allowed, so "connected" used to mean that NOOP had asked once without
/// an error. That also held after a request nobody saw, and the app then said it was connected, read nothing and
/// never asked again. The share status settles it: the permission sheet decides every type at once, so types
/// that are all still undecided mean no decision was ever made.
enum HealthConnectionPolicy {
    /// Set while the wearer has disconnected Apple Health in the app. iOS lets no app give a permission back, so
    /// the grant alone would reconnect at the next launch. Connecting again clears it.
    private static let disconnectedKey = "noop.health.disconnected"

    static func isDisconnected(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: disconnectedKey)
    }

    static func setDisconnected(_ disconnected: Bool, in defaults: UserDefaults = .standard) {
        if disconnected { defaults.set(true, forKey: disconnectedKey) } else { defaults.removeObject(forKey: disconnectedKey) }
    }

    /// A launch may resume the connection, unless the wearer disconnected it.
    static func resumes(anyWriteGranted: Bool, everyWriteUndecided: Bool, askedBefore: Bool,
                        disconnected: Bool = false) -> Bool {
        !disconnected && (anyWriteGranted || (askedBefore && !everyWriteUndecided))
    }

    /// A request that came back without an error connected Apple Health.
    static func requestConnects(everyWriteUndecided: Bool) -> Bool { !everyWriteUndecided }

    /// HealthKit refused because the app was signed without Apple's Health permission, which no wearer can allow.
    /// HealthKit names it only in the text of its error, the same text in every language.
    static func signatureLacksHealth(errorText: String) -> Bool {
        errorText.localizedCaseInsensitiveContains("entitlement")
    }

    /// The wearer is asked again, only where a sheet can be shown. A changed list of types always asks. Types
    /// HealthKit reports as undecided ask once a launch, so a sheet put away unanswered does not come back with
    /// every refresh.
    static func asksAgain(inForeground: Bool, typeListChanged: Bool, healthReportsUndecided: Bool,
                          askedThisLaunch: Bool) -> Bool {
        inForeground && (typeListChanged || (healthReportsUndecided && !askedThisLaunch))
    }
}
