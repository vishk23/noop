import Foundation

/// How the three daily scores are named (owner, 2026-12-07).
///
/// By default they carry WHOOP's English names in every language: Recovery, Strain and Sleep. That was the
/// intent from the start, so that nobody has to learn a second set of words for the same three numbers and
/// the app does not have to translate them; it is also what testers kept asking for (DX23876/noop#93).
/// The language settings offer one switch, `inAppLanguageKey`, that names them in the app's language instead.
///
/// The switch does not change the text of a sentence here and there: every catalogue string that names a score
/// has a second translation in the `ScoreNames` table, written for the translated name with its own grammar, and
/// the app's bundle reads that table first while the switch is on (`ScoreNamesBundle`). The
/// switch therefore takes effect when NOOP is opened again, like the language itself.
public enum ScoreNaming {
    /// UserDefaults key, the same string on Android's prefs. Off (absent) means WHOOP's English names.
    public static let inAppLanguageKey = "noop.scoreNamesInAppLanguage"

    /// The string table holding the translated-name variants.
    public static let tableName = "ScoreNames"

    /// Languages whose `ScoreNames` table is written; elsewhere the switch would change nothing, so it is not offered.
    public static let translatedLanguages: Set<String> = ["de"]

    /// Whether the language the app runs in has translated score names.
    public static var translatedHere: Bool {
        let tag = Bundle.main.preferredLocalizations.first ?? "en"
        return translatedLanguages.contains(String(tag.split(separator: "-").first ?? Substring(tag)))
    }

    /// Whether the scores are named in the app's language, as stored.
    public static func inAppLanguage(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: inAppLanguageKey)
    }

    /// The English name of each score, shown in every language while the switch is off.
    public static func englishName(_ theme: DomainTheme) -> String? {
        switch theme {
        case .charge: return "Recovery"
        case .effort: return "Strain"
        case .rest:   return "Sleep"
        case .stress: return nil
        }
    }
}
