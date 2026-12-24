import XCTest
@testable import NOOP_Staging

/// A HealthKit query that never calls its handler must not hold the Health sync forever: past the limit the
/// wait ends and the query is stopped, and an answer is still taken when it comes in time.
final class HealthQueryWaitTests: XCTestCase {
    private final class Stops: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.lock(); count += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    }

    func testAnswerInTimeIsReturnedAndNothingIsStopped() async throws {
        let stops = Stops()
        let value = try await HealthQueryWait.wait(limit: .seconds(5)) { (answer: HealthQueryAnswer<Int>) in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { answer.resume(returning: 7) }
            return { stops.add() }
        }
        XCTAssertEqual(value, 7)
        XCTAssertEqual(stops.value, 0)
    }

    func testSilentQueryTimesOutAndIsStoppedOnce() async {
        let stops = Stops()
        do {
            _ = try await HealthQueryWait.wait(limit: .milliseconds(50)) { (_: HealthQueryAnswer<Int>) in
                { stops.add() }
            }
            XCTFail("a query that never answers must time out")
        } catch {
            XCTAssertTrue(error is HealthQueryWait.TimedOut)
        }
        XCTAssertEqual(stops.value, 1)
    }

    func testLateAnswerAfterTimeoutIsDropped() async throws {
        var late: HealthQueryAnswer<Int>?
        await XCTAssertThrowsErrorAsync(try await HealthQueryWait.wait(limit: .milliseconds(50)) { answer in
            late = answer
            return {}
        })
        // Resuming a continuation twice traps, so this line passing is the assertion.
        late?.resume(returning: 1)
    }

    func testNoLimitWaitsForTheAnswer() async throws {
        let value = try await HealthQueryWait.$limit.withValue(nil) {
            try await HealthQueryWait.wait(limit: HealthQueryWait.limit) { (answer: HealthQueryAnswer<String>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { answer.resume(returning: "ten years") }
                return {}
            }
        }
        XCTAssertEqual(value, "ten years")
    }

    func testNormalPassesHaveALimit() {
        XCTAssertEqual(HealthQueryWait.limit, .seconds(120))
    }

    /// The follow-up passes `sync` starts after the full-history import must not inherit its "no limit".
    func testTaskStartedAfterTheImportGetsTheLimitBack() async {
        let inherited = await HealthQueryWait.$limit.withValue(nil) { () async -> Duration? in
            let task = HealthQueryWait.$limit.withValue(HealthQueryWait.normalLimit) {
                Task { HealthQueryWait.limit }
            }
            return await task.value
        }
        XCTAssertEqual(inherited, .seconds(120))
    }

    private func XCTAssertThrowsErrorAsync<T>(_ body: @autoclosure () async throws -> T,
                                              file: StaticString = #filePath, line: UInt = #line) async {
        do { _ = try await body(); XCTFail("expected an error", file: file, line: line) } catch {}
    }
}
