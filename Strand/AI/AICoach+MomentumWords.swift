import Foundation
import StrandCore

/// The coach writing the Momentum rows in its own words once a day (`MomentumWords`). Shared with the Android core.
///
/// Analysis migration required: no. Presentation only.
extension AICoachEngine {

    /// Words today's Momentum rows that have none yet, in one call on the cheap card model. Returns whether new
    /// words were stored, so a screen knows to read the feed again. Runs only with the coach on and its data
    /// access granted, after the first-use note, never while another turn is running, at most
    /// `MomentumWords.maxAttemptsPerDay` times a day.
    @discardableResult
    func wordMomentumIfNeeded(now: Date = Date()) async -> Bool {
        guard CoachFeaturePrefs.isEnabled, isConfigured, dataConsent, !sending,
              toolConsent.enabled.contains(.coreBiometrics) else { return false }
        let day = LogicalDay.key(now)
        let pending = MomentumWords.pending(day: day)
        guard !pending.isEmpty else { return false }
        MomentumWords.noteAttempt(day: day)
        let system = persona.systemPreamble + "\n\n" + ForgeCoachNotes.languageClause + "\n\n"
            + ForgeCoachNotes.voiceClause + "\n\n" + CoachReplyLanguage.current.promptClause
        let user = MomentumWords.instruction(pending, saidToday: headlinesToday(now: now))
        guard let reply = await cheapComplete(system: system, user: user, role: .cardAnalysis) else { return false }
        let words = MomentumWords.parse(reply, templates: pending,
                                        effortOutOf100: UnitPrefs.currentEffortScale() == .hundred)
        guard !words.isEmpty else { return false }
        MomentumWords.store(words, day: day)
        return true
    }
}
