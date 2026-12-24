#if os(iOS)
import BackgroundTasks
import Foundation

/// Best-effort, one-shot iOS maintenance. It is an optimisation only: opening Coach always reconciles
/// and indexes the relevant backlog even if iOS never grants background execution.
enum SemanticMemoryBackgroundTask {
    static var identifier: String {
        (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".semanticmemory"
    }

    @MainActor private static weak var coach: AICoachEngine?

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(processingTask)
        }
    }

    @MainActor
    static func attach(coach: AICoachEngine) {
        self.coach = coach
    }

    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = true
        request.earliestBeginDate = nextNightlyWindow()
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGProcessingTask) {
        let work = Task { @MainActor in
            guard let coach, CoachFeaturePrefs.isEnabled,
                  CoachSemanticMemory.shared.isEnabled else {
                task.setTaskCompleted(success: true)
                schedule()
                return
            }
            await coach.performSemanticMemoryMaintenance()
            task.setTaskCompleted(success: !Task.isCancelled)
            schedule()
        }
        task.expirationHandler = {
            work.cancel()
            Task { @MainActor in
                await coach?.unloadSemanticMemory()
            }
        }
    }

    /// "Build memory now" on iOS 26 and later: a run the wearer started, which iOS lets continue with a progress
    /// display when the app is left. Returns false where it is unavailable or refused, and the caller then builds in
    /// the foreground as before.
    @MainActor
    static func startContinuedBuild(coach: AICoachEngine) -> Bool {
        guard #available(iOS 26.0, *) else { return false }
        let id = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".semanticmemory.build."
            + String(UUID().uuidString.prefix(8))
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            guard let continued = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handleContinued(continued, coach: coach)
        }
        guard registered else { return false }
        let request = BGContinuedProcessingTaskRequest(
            identifier: id,
            title: String(localized: "Building the coach's memory"),
            subtitle: String(localized: "Runs on while you use other apps."))
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            return true
        } catch {
            return false
        }
    }

    @available(iOS 26.0, *)
    private static func handleContinued(_ task: BGContinuedProcessingTask, coach: AICoachEngine) {
        let work = Task { @MainActor in
            let memory = CoachSemanticMemory.shared
            let startIndexed = memory.status.indexedDocuments
            let total = max(1, memory.status.pendingDocuments)
            task.progress.totalUnitCount = Int64(total)
            let monitor = Task { @MainActor in
                while !Task.isCancelled {
                    let done = max(0, memory.status.indexedDocuments - startIndexed)
                    task.progress.completedUnitCount = Int64(min(done, total))
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            await coach.performSemanticMemoryMaintenance(limit: nil, context: .userStarted)
            monitor.cancel()
            // Finished only when nothing is left: a build stopped by the wearer, the pace rule or a consent change
            // is reported as not done.
            let finished = !Task.isCancelled && memory.status.pendingDocuments == 0
            if finished { task.progress.completedUnitCount = task.progress.totalUnitCount }
            task.setTaskCompleted(success: finished)
        }
        task.expirationHandler = { work.cancel() }
    }

    /// A nightly preference, never a promise: BGTaskScheduler may deliver substantially later.
    private static func nextNightlyWindow(now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let tonight = calendar.date(byAdding: .hour, value: 2, to: startOfToday)
            ?? now.addingTimeInterval(3_600)
        return tonight > now ? tonight : (calendar.date(byAdding: .day, value: 1, to: tonight)
            ?? now.addingTimeInterval(86_400))
    }
}
#endif
