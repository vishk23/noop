#if os(iOS)
import Foundation
import HealthKit

/// Waits for one HealthKit query's answer, for at most `limit`.
///
/// A query started while the phone locks or unlocks can stay at "Initiating connection to query server" and
/// never call its handler (seen on iOS 27.2.1). The pass awaiting it then holds `HealthKitBridge.syncing` for
/// good: the Apple Health page reads "Syncing", every later sync is refused as already running, and only
/// killing the app ends it. Past the limit the query is stopped and the wait ends the way that query's own
/// failure would, so the pass finishes and the next one reads again.
enum HealthQueryWait {
    /// A normal pass reads about a month (plus sparse body measurements over ten years) and runs in seconds,
    /// so two minutes per query is ample. The full-history import, one read of up to ten years, sets `nil`
    /// (no limit) for its whole pass.
    @TaskLocal static var limit: Duration? = normalLimit
    static let normalLimit: Duration = .seconds(120)

    struct TimedOut: LocalizedError {
        var errorDescription: String? { String(localized: "Apple Health did not answer in time.") }
    }

    /// Execute the query `make` builds and wait for what its handler passes to `answer`. Throws `TimedOut`
    /// past `limit`.
    static func run<T>(_ store: HKHealthStore, isolation: isolated (any Actor)? = #isolation,
                       _ make: (_ answer: HealthQueryAnswer<T>) -> HKQuery) async throws -> T {
        try await wait(limit: limit, isolation: isolation) { answer in
            let query = make(answer)
            store.execute(query)
            return { store.stop(query) }
        }
    }

    /// `run` for a caller that turns a failed read into a value: `ifTimedOut` is that value.
    static func run<T>(_ store: HKHealthStore, ifTimedOut: T, isolation: isolated (any Actor)? = #isolation,
                       _ make: (_ answer: HealthQueryAnswer<T>) -> HKQuery) async -> T {
        (try? await run(store, isolation: isolation, make)) ?? ifTimedOut
    }

    /// `start` begins the work and returns how to stop it. Whichever comes first wins: the answer, or the
    /// limit, which stops the work. A later answer is dropped.
    static func wait<T>(limit: Duration?, isolation: isolated (any Actor)? = #isolation,
                        _ start: (_ answer: HealthQueryAnswer<T>) -> () -> Void) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            let answer = HealthQueryAnswer(cont)
            let stop = start(answer)
            guard let limit else { return }
            answer.arm(stop: stop, timer: Task {
                guard (try? await Task.sleep(for: limit)) != nil else { return }
                answer.timeOut()
            })
        }
    }
}

/// Hands a query handler's result to the waiting pass, once. Spelled like `CheckedContinuation`, so a handler
/// written for one reads the same.
// @unchecked: every stored property is read and written under `lock`.
final class HealthQueryAnswer<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Error>?
    private var stop: (() -> Void)?
    private var timer: Task<Void, Never>?

    fileprivate init(_ cont: CheckedContinuation<T, Error>) { self.cont = cont }

    func resume(returning value: sending T) { finish(.success(value)) }
    func resume(throwing error: Error) { finish(.failure(error)) }

    fileprivate func arm(stop: @escaping () -> Void, timer: Task<Void, Never>) {
        lock.lock()
        let answered = cont == nil
        if !answered { (self.stop, self.timer) = (stop, timer) }
        lock.unlock()
        if answered { timer.cancel() }
    }

    fileprivate func timeOut() {
        lock.lock()
        let stop = cont == nil ? nil : self.stop
        lock.unlock()
        stop?()
        finish(.failure(HealthQueryWait.TimedOut()))
    }

    private func finish(_ result: sending Result<T, Error>) {
        lock.lock()
        let cont = self.cont, timer = self.timer
        (self.cont, self.stop, self.timer) = (nil, nil, nil)
        lock.unlock()
        timer?.cancel()
        cont?.resume(with: result)
    }
}
#endif
