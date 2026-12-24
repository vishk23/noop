import Foundation
#if os(Android)
import CJNI
#endif

/// Waits for a semaphore that a detached task signals, the one way every blocking Android entry point waits.
///
/// A plain `wait()` on Android's main thread deadlocks whenever the awaited work needs the main actor: the main actor
/// runs on the main thread's looper, and that thread is the one stuck waiting. Kotlin reaches the core on the main
/// thread from Compose taps and from `Application.onCreate` (saving rest days through `prefs.write`, the daily weigh-in
/// reminder through `weight.nextReminder`), and the app then hung for good on its splash screen at every launch
/// (issues #101 and #81). On the main thread this wait therefore runs the main queue's pending work while it waits.
enum BlockingWait {
    static func wait(_ done: DispatchSemaphore) {
        #if os(Android)
        if noop_is_main_thread() != 0 {
            while done.wait(timeout: .now() + .milliseconds(2)) == .timedOut {
                noop_pump_main_queue()
            }
            return
        }
        #endif
        done.wait()
    }
}
