import Foundation
import StrandTraining
import WhoopStore

// MARK: - Training Studio: signals from the rest of the app (round-2 plan C.P6)
//
// A journal answer of last night's alcohol or of stress, cramps, back pain or tiredness logged in the cycle notes, and
// a sleep debt of three nights or more each become a reason for the morning's lighter-day offer. Only offers: none of
// them changes the plan, none makes a rest advice softer, and the cycle phase itself never plans anything.
//
// Analysis migration required: no. Read when the offer is built.

public enum StudioAppSignals {
    /// Cycle symptoms that offer a lighter day.
    public static let cycleSymptoms: Set<String> = ["cramps", "back_pain", "tired"]

    /// The signals for `today`: yesterday's journal answers (a journal day is the day the wearer lived, asked about
    /// the next morning, so last night's alcohol sits on yesterday and reaches one morning only, S47), today's cycle
    /// symptoms, the sleep-debt rule.
    public static func signals(journal: [JournalEntry], cycleSymptomsToday: Set<String>, sleepDebt: Bool,
                               today: String) -> [PlanAdaptation.Because] {
        let yesterday = StudioDay.add(today, -1)
        let recent = journal.filter { $0.day == yesterday && $0.answeredYes }
        func asked(_ word: String) -> Bool { recent.contains { $0.question.lowercased().contains(word) } }
        var out: [PlanAdaptation.Because] = []
        if asked("alcohol") { out.append(.journalAlcohol) }
        if asked("stress") { out.append(.journalStress) }
        if !cycleSymptomsToday.isDisjoint(with: cycleSymptoms) { out.append(.cycleSymptoms) }
        if sleepDebt { out.append(.sleepDebt) }
        return out
    }
}
