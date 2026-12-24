import Foundation
import ObjectiveC

/// Reads the `ScoreNames` table before `Localizable` while the wearer names the scores in the app's language
/// (`ScoreNaming.inAppLanguageKey`). Every catalogue string that names Recovery, Strain or Sleep has its
/// translated-name variant there, written with the grammar the translated word needs; a key the table lacks
/// falls through to the ordinary lookup, so the switch can never blank a string.
///
/// One switch point instead of a branch at every call site: SwiftUI's `Text`, `String(localized:)` and the
/// format strings all resolve through the main bundle's lookup. Installed once at launch, which is why the
/// switch, like the language, applies when NOOP is opened again.
public final class ScoreNamesBundle: Bundle, @unchecked Sendable {
    private static let missing = "\u{1}noop.missing\u{1}"

    override public func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if tableName == nil || tableName == "Localizable" {
            let named = super.localizedString(forKey: key, value: Self.missing, table: ScoreNaming.tableName)
            if named != Self.missing { return named }
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }

    /// `String(localized:)` reaches neither public lookup: it calls the private
    /// `_localizedStringForKey:value:table:localizations:` directly, which a probe against a subclassed bundle
    /// showed (2026-12-07; on the simulator the help card under the rings stayed English while the rings above it
    /// switched). Only that selector is answered here; everything it does not find goes to `Bundle`'s own
    /// implementation, and on a system without the method nothing ever sends it.
    private typealias PrivateLookup = @convention(c) (AnyObject, Selector, NSString, NSString?, NSString?, NSArray?) -> NSString
    private static let privateSelector = NSSelectorFromString("_localizedStringForKey:value:table:localizations:")
    private static let privateOriginal: PrivateLookup? = class_getInstanceMethod(Bundle.self, privateSelector)
        .map { unsafeBitCast(method_getImplementation($0), to: PrivateLookup.self) }

    @objc(_localizedStringForKey:value:table:localizations:)
    func scoreNamesPrivateLookup(_ key: NSString, value: NSString?, table: NSString?, localizations: NSArray?) -> NSString {
        if table == nil || table == "Localizable" {
            let named = super.localizedString(forKey: key as String, value: Self.missing, table: ScoreNaming.tableName)
            if named != Self.missing { return named as NSString }
        }
        guard let original = Self.privateOriginal else {
            return super.localizedString(forKey: key as String, value: value as String?, table: table as String?) as NSString
        }
        return original(self, Self.privateSelector, key, value, table, localizations)
    }

    /// Swaps the main bundle's class when the switch is on. Idempotent; does nothing while it is off. An
    /// extension (widgets, complications) passes the App Group's defaults, where the app mirrors the switch.
    public static func installIfChosen(_ defaults: UserDefaults = .standard) {
        guard ScoreNaming.inAppLanguage(defaults), !(Bundle.main is ScoreNamesBundle) else { return }
        object_setClass(Bundle.main, ScoreNamesBundle.self)
    }
}
