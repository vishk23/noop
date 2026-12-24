import Foundation
import StrandCore

/// The coach's journal jobs on Apple (journal plan 2026-12-07): sorting the imported wordings the table does not
/// know, and setting up an own entry from one sentence. The instructions and every check live in the core
/// (`JournalCleanup`), so Android sends the same words and accepts the same lines; this file only makes the call.
///
/// The stronger model, because a wrong match folds years of answers into the wrong entry. Only the wordings (or the
/// one sentence) leave the device, only with the Coach on and configured, and nothing is applied before the
/// wearer confirms.
extension AICoachEngine {

    /// Proposals for the unknown wordings, nil when there was no usable answer (Coach off, no key, failed call,
    /// or a reply with no line that passed the checks).
    func journalCleanupSuggestions(for wordings: [String]) async -> [JournalCleanup.Suggestion]? {
        guard CoachFeaturePrefs.isEnabled, isConfigured, !wordings.isEmpty else { return nil }
        let language = JournalLanguage.tag
        guard let reply = await strongComplete(system: JournalCleanup.system,
                                               user: JournalCleanup.prompt(wordings: wordings, languageTag: language))
        else { return nil }
        return JournalCleanup.parse(reply, wordings: wordings, languageTag: language)
    }

    /// The entry one sentence describes, nil when there was no usable answer.
    func journalAssistantEntry(for sentence: String) async -> JournalCleanup.AssistantResult? {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CoachFeaturePrefs.isEnabled, isConfigured, !trimmed.isEmpty else { return nil }
        guard let reply = await strongComplete(
            system: JournalCleanup.assistantSystem,
            user: JournalCleanup.assistantPrompt(trimmed, languageTag: JournalLanguage.tag))
        else { return nil }
        return JournalCleanup.parseAssistant(reply)
    }
}
