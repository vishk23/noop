import Foundation

/// The app language the journal names its entries in, one value for both apps: the iPhone reads its bundle, Android
/// sets it with the language table it loads (`CoreLocalization.load`). Shared code reads this instead of asking the
/// platform, which on Android knows no language at all.
public enum JournalLanguage {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var value: String?

    public static var tag: String {
        get {
            lock.lock(); defer { lock.unlock() }
            return value ?? Bundle.main.preferredLocalizations.first ?? "en"
        }
        set {
            lock.lock(); value = newValue; lock.unlock()
        }
    }
}
