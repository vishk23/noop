import Foundation
import StrandImport
import WhoopStore

// JournalExport.swift — the journal in the CSV export (journal plan 2026-12-07, section I). `journal_entries.csv`
// keeps the WHOOP shape so the archive re-imports: imported answers keep their own wording, every other answer is
// named in English, which the importer resolves back to its entry. `journal_events.csv` carries what the WHOOP shape
// cannot: amounts, times, durations, the feeling scales and where each answer came from.
//
// Analysis migration required: no. Export only.

public enum JournalExport {

    /// WHOOP-shaped rows: the imported rows as they are, plus one row per other answered day and entry, named in
    /// English (an own entry by its own name). Feelings and derived entries stay out (they have no yes/no of
    /// their own); a day and entry an imported row already covers is not repeated.
    public static func whoopRows(imported: [JournalEntry], observations: [JournalObservation],
                                 settings: [String: JournalBehaviourSetting]) -> [JournalEntry] {
        let resolver = JournalWordingResolver.latest
        var covered = Set(imported.map { $0.day + "|" + JournalAnswers.key(forStored: $0.question, resolver: resolver) })
        var out = imported
        for o in observations.sorted(by: { ($0.day, $0.behaviourId) < ($1.day, $1.behaviourId) }) {
            guard let answer = o.answer, o.provenance != .derived, o.scale == nil,
                  JournalBehaviourCatalog.behaviour(o.behaviourId)?.isFeeling != true else { continue }
            let key = JournalAnswers.key(of: o)
            guard covered.insert(o.day + "|" + key).inserted else { continue }
            out.append(JournalEntry(day: o.day, question: JournalAnswers.displayName(key, languageTag: "en", settings: settings),
                                    answeredYes: answer, notes: o.note, numericValue: o.amount))
        }
        return out
    }

    /// One row per day and entry with everything the journal knows: the English name and the key, the answer,
    /// amount and unit, first and last time (local), minutes, the feeling scale, provenance and sources.
    public static func eventsCSV(_ observations: [JournalObservation], settings: [String: JournalBehaviourSetting],
                                 timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        func time(_ ts: Int?) -> String? { ts.map { formatter.string(from: Date(timeIntervalSince1970: TimeInterval($0))) } }
        func number(_ v: Double?) -> String? {
            v.map { $0 == $0.rounded() ? String(Int($0)) : String(format: "%.2f", $0) }
        }
        let rows = observations.sorted { ($0.day, $0.behaviourId) < ($1.day, $1.behaviourId) }.map { o -> [String?] in
            [o.day, o.behaviourId, JournalAnswers.displayName(o.behaviourId, languageTag: "en", settings: settings),
             o.answer.map { $0 ? "true" : "false" }, number(o.amount), o.unit, o.count > 1 ? String(o.count) : nil,
             time(o.firstTs), time(o.lastTs), number(o.durationMinutes), o.scale.map(String.init),
             o.provenance.rawValue, o.sources.joined(separator: " "), o.note]
        }
        return WhoopCsvExporter.table(["Day", "Entry key", "Entry", "Answer", "Amount", "Unit", "Times", "First time",
                                       "Last time", "Minutes", "Scale", "Provenance", "Sources", "Note"], rows)
    }
}
