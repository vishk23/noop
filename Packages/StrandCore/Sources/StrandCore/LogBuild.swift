import Foundation

// LogBuild.swift: how far the strap log is, and why it could not be built. One place for both platforms, so a
// percentage or a reason cannot mean two things. The screens only word it.

/// The two things the apps put together: the strap log for the share sheet, and the report bundle with it.
public enum LogBuildFlow: String, CaseIterable, Sendable {
    case share, report

    /// The steps in the order they run, with their share of the whole.
    public var steps: [(step: LogBuildStep, weight: Int)] {
        switch self {
        case .share: return [(.device, 10), (.workouts, 20), (.days, 20), (.night, 30), (.text, 20)]
        case .report: return [(.database, 60), (.text, 40)]
        }
    }

    /// Percent done while `step` is `part` done (0 to 1). Never below what the earlier steps reached, never above
    /// 99: the hundredth percent is the sheet opening, which the caller shows by taking the bar away.
    public func percent(_ step: LogBuildStep, part: Double = 0) -> Int {
        var before = 0
        for entry in steps {
            if entry.step == step {
                let inside = part.isFinite ? min(1, max(0, part)) * Double(entry.weight) : 0
                return min(99, before + Int(inside))
            }
            before += entry.weight
        }
        return 0
    }
}

public enum LogBuildStep: String, CaseIterable, Sendable {
    case device, workouts, days, night, database, text
}

/// Why a log did not come out, in the words a screen can act on.
public enum LogBuildFailure: String, CaseIterable, Error, Sendable {
    /// The device has no room left for the file.
    case noSpace
    /// The file could not be written for another reason.
    case notWritten
    /// There was nothing to put in.
    case empty

    /// The reason behind a write error.
    public static func of(_ error: Error) -> LogBuildFailure {
        if let known = error as? LogBuildFailure { return known }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == CocoaError.fileWriteOutOfSpace.rawValue { return .noSpace }
        if ns.domain == NSPOSIXErrorDomain, ns.code == 28 { return .noSpace } // ENOSPC
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? Error, under as NSError !== ns { return of(under) }
        return .notWritten
    }
}

/// Runs `work` and stops WAITING for it after `seconds`. A task group cannot do this: it waits for every child
/// before it returns, so a read that ignores cancellation held the old deadline open for as long as it ran.
public func withinSeconds<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
    let once = ResumeOnce<T>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            once.arm(continuation)
            let task = Task { once.resume(await work()) }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                if once.resume(nil) { task.cancel() }
            }
            once.onCancel = { task.cancel() }
        }
    } onCancel: {
        once.cancelled()
    }
}

private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var isCancelled = false
    var onCancel: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return cancelHook }
        set { lock.lock(); cancelHook = newValue; let now = isCancelled; lock.unlock(); if now { newValue?() } }
    }
    private var cancelHook: (() -> Void)?

    func arm(_ continuation: CheckedContinuation<T?, Never>) {
        lock.lock()
        if isCancelled { lock.unlock(); continuation.resume(returning: nil); return }
        self.continuation = continuation
        lock.unlock()
    }

    @discardableResult
    func resume(_ value: T?) -> Bool {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: value)
        return waiting != nil
    }

    func cancelled() {
        lock.lock(); isCancelled = true; let hook = cancelHook; lock.unlock()
        hook?()
        resume(nil)
    }
}
