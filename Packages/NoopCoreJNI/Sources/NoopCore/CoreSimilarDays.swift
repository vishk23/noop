import Foundation
import StrandCore
import WhoopStore

/// "Nights like this one" for Android (plan 2026-12-12, package 4): the same read (`SimilarDaysRead`) and the same
/// words (`SimilarNightsText`) the iPhone's sleep page shows. Analysis migration required: no (read on demand,
/// nothing stored).
enum CoreSimilarDays {
    struct Wire: Encodable {
        let day: String
        let count: Int
        let words: SimilarNightsText.Words
    }

    static func run(_ op: String, args: [String: Any], store: WhoopStore, reader: StoreReader) async -> String? {
        guard op == "sleep.similarNights", let day = args["day"] as? String else { return nil }
        let lang = args["lang"] as? String ?? "en"
        guard let finding = await SimilarDaysRead.nights(like: day, reader: reader) else { return "null" }
        let settings = Dictionary(((try? await store.journalBehaviourSettings()) ?? []).map { ($0.id, $0) },
                                  uniquingKeysWith: { _, b in b })
        guard let words = SimilarNightsText.words(finding, name: {
            JournalAnswers.displayName($0, languageTag: lang, settings: settings)
        }) else { return "null" }
        return CoreRead.json(Wire(day: day, count: finding.nights.count, words: words))
    }
}
