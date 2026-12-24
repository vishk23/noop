#if DEBUG
import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - WatchDemo — DEBUG-only screenshot screens
//
// The simulator has no paired phone and cannot tap, so `NOOP_DEMO_SCREEN=<key>` roots the app at one
// screen, and `seedIfNeeded` writes a believable demo bundle and training pack when nothing has ever
// synced. Each area answers its own keys (`WatchTodayDemo`, `WatchLogDemo`, `WatchTrainingDemo`); a key
// nobody knows opens the page deck at the page of that name, or Today. Compiled out of release builds.
enum WatchDemo {
    static func seedIfNeeded() {
        WatchTodayDemo.seedIfNeeded()
        WatchTrainingDemo.seedIfNeeded()
    }

    @ViewBuilder static func view(for key: String) -> some View {
        if key.hasPrefix("deck-"), let page = WatchRootView.Page(rawValue: String(key.dropFirst(5))) {
            // The whole deck opened on one page, as a real launch does ("deck-training").
            WatchRootView(initialPage: page)
        } else if let v = WatchTodayDemo.view(for: key) {
            v
        } else if let v = WatchLogDemo.view(for: key) {
            v
        } else if let v = WatchTrainingDemo.view(for: key) {
            v
        } else {
            WatchRootView(initialPage: WatchRootView.Page(rawValue: key) ?? .today)
        }
    }
}
#endif
