#if os(iOS)
import BackgroundTasks
import Foundation
import WhoopStore

/// The nightly store compaction's wake (`StoreCompaction` in WhoopStore decides everything; this only asks
/// iOS for the time and hands it over).
///
/// A `BGProcessingTask` with external power: the VACUUM rewrites the whole store, minutes on a multi-GB
/// file, which is the long, deferrable kind of work iOS grants while the phone charges, usually at night.
/// Re-armed every night from inside its own handler; on a store with few free pages a run reads three
/// pragmas and ends. Not while the strap hands history over (`LiveState.backfilling`): the backfill writes
/// through its own pool, and those writes would wait for the VACUUM and fail after their busy timeout.
/// When iOS takes the time back, the VACUUM is interrupted and rolls back; the store stays as it was.
@MainActor
enum StoreCompactionBackgroundScheduler {
    static let taskIdentifier = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".storecompact"

    /// Register at launch, before the first scene connects.
    static func register(store: @escaping @MainActor () async -> WhoopStore?,
                         syncRunning: @escaping @MainActor () -> Bool,
                         log: @escaping @MainActor (String) -> Void) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let completion = TaskCompletionGuard(task: processing)
            let running = RunningStore()
            let worker = Task { @MainActor in
                // Arm the next night first, so an expiry never leaves the compaction unscheduled.
                schedule()
                if syncRunning() {
                    log(StoreCompaction.Report.skipped(.syncRunning).logLine)
                    completion.finish(success: true)
                    return
                }
                guard let store = await store() else {
                    completion.finish(success: false)
                    return
                }
                running.set(store)
                let report = await store.compactIfWorthIt()
                running.set(nil)
                log(report.logLine)
                completion.finish(success: report.outcome != .interrupted)
            }
            processing.expirationHandler = {
                running.get()?.interruptCompaction()
                worker.cancel()
                completion.finish(success: false)
            }
        }
    }

    /// Keep exactly one pending request for the coming night.
    static func schedule(now: Date = Date()) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        let request = BGProcessingTaskRequest(identifier: taskIdentifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = true
        request.earliestBeginDate = nextNight(after: now)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 03:00 tonight, or tomorrow when that has passed. A preference only: iOS picks the actual time.
    static func nextNight(after now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let tonight = calendar.date(byAdding: .hour, value: 3, to: today) ?? now.addingTimeInterval(3_600)
        return tonight > now ? tonight : (calendar.date(byAdding: .day, value: 1, to: tonight)
            ?? now.addingTimeInterval(86_400))
    }

    /// The store the running compaction uses, for the expiration handler, which iOS calls on its own queue.
    private final class RunningStore: @unchecked Sendable {
        private let lock = NSLock()
        private var store: WhoopStore?
        func set(_ value: WhoopStore?) { lock.lock(); store = value; lock.unlock() }
        func get() -> WhoopStore? { lock.lock(); defer { lock.unlock() }; return store }
    }

    /// Its own copy, as every other scheduler here keeps: a double `setTaskCompleted` is a programmer error
    /// and a never-completed task gets the app killed, so the worker and the expiry race with one winner.
    private final class TaskCompletionGuard: @unchecked Sendable {
        private let task: BGTask
        private let lock = NSLock()
        private var finished = false

        init(task: BGTask) { self.task = task }

        func finish(success: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: success)
            task.expirationHandler = nil
        }
    }
}
#endif
