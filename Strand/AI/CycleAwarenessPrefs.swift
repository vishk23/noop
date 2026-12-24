import Foundation
import StrandAnalytics

/// The cycle-awareness opt-in (default off, the most sensitive health category, manual-first): one UserDefaults
/// key, written by the Settings toggle and the card's opt-in, read by the coach (`AppModel.cycleAwarenessKey`).
enum CycleAwarenessPrefs {
    static let key = "noopCycleAwareness"
    /// Phase 3 (Q55): the cloud coach gets the cycle phase only with this separate, explicit consent. Default off,
    /// never preselected, and deliberately not carried in a backup: consent to send it is given on the device.
    static let coachConsentKey = "coach.cyclePhaseConsent"

    /// Whether any phase reading may run for this wearer: tracking on, the one audience rule (`CycleAudience`) and
    /// no profile state that switches phases off (`CycleContext`).
    static func phaseApplies(_ d: UserDefaults = .standard) -> Bool {
        CycleAudience.applies(sex: d.string(forKey: "profile.sex") ?? "",
                              bodyFormulaSex: d.string(forKey: "profile.bodyFormulaSex") ?? "",
                              trackingOn: d.bool(forKey: key),
                              context: CycleContext.stored(d.string(forKey: CycleContext.key)))
    }

    /// Whether the coach may read the phase: everything `phaseApplies` needs, plus the separate consent.
    static func coachMayReadPhase(_ d: UserDefaults = .standard) -> Bool {
        phaseApplies(d) && d.bool(forKey: coachConsentKey)
    }
}
