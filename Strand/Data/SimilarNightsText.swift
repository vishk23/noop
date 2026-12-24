import Foundation
import StrandCore

/// The words of the "Nights like this one" card (plan 2026-12-12, package 4), one text for both phones (Android reads it
/// through the core op `sleep.similarNights`). It counts what came after the wearer's own most similar nights and what
/// the journal said the evening before; it never says why.
enum SimilarNightsText {
    struct Words: Equatable, Encodable {
        let title: String
        let summary: String
        /// What the journal said more often than usual the evening before, nil when nothing stands out or too few of
        /// those nights have a journal.
        let evening: String?
        let footnote: String
    }

    /// An evening item is named when at least this many of the nights had it, out of at least `minimumJournalNights`.
    static let minimumCount = 2
    static let minimumJournalNights = 3

    /// The card's words, or nil when it has nothing to say: without a Charge after the similar nights and without an
    /// evening that stands out, "these nights looked alike" alone tells the wearer nothing (owner, 2026-12-12).
    static func words(_ finding: SimilarDaysRead.Finding, name: (String) -> String) -> Words? {
        let n = finding.nights.count
        var evening: String?
        if finding.journalNights >= minimumJournalNights {
            let total = finding.nights.count
            let items = finding.eveningBefore.filter { $0.count >= minimumCount }.prefix(2)
                .map { String(localized: "\(name($0.label)) (\($0.count) of \(total))") }
            if !items.isEmpty {
                let list = items.joined(separator: ", ")  // at most two; no ListFormatter in the Android core
                evening = String(localized: "The evening before, more often than usual: \(list).")
            }
        }
        let summary: String
        if let after = finding.chargeAfter {
            let charge = Int(after.mean.rounded())
            summary = String(localized: "Of your \(n) most similar nights, Charge the next morning was \(charge) on average.")
        } else if let line = evening {
            // The evening is then the one thing worth saying, and it leads.
            summary = line
            evening = nil
        } else {
            return nil
        }
        return Words(title: String(localized: "Nights like this one"), summary: summary, evening: evening,
                     footnote: String(localized: "Similar nights show what came with them, not what caused them."))
    }
}
