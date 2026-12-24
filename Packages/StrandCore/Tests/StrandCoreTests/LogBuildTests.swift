import XCTest
@testable import StrandCore

final class LogBuildTests: XCTestCase {
    func testEveryFlowSumsToAHundredAndNeverGoesBack() {
        for flow in LogBuildFlow.allCases {
            XCTAssertEqual(flow.steps.reduce(0) { $0 + $1.weight }, 100)
            var last = 0
            for entry in flow.steps {
                for part in stride(from: 0.0, through: 1.0, by: 0.1) {
                    let now = flow.percent(entry.step, part: part)
                    XCTAssertGreaterThanOrEqual(now, last)
                    last = now
                }
            }
            XCTAssertEqual(last, 99)
        }
        XCTAssertEqual(LogBuildFlow.report.percent(.database, part: 0.5), 30)
        XCTAssertEqual(LogBuildFlow.report.percent(.database, part: .nan), 0)
        XCTAssertEqual(LogBuildFlow.report.percent(.text, part: 7), 99)
    }

    func testAFullDeviceIsNamedAndAnythingElseIsNot() {
        XCTAssertEqual(LogBuildFailure.of(CocoaError(.fileWriteOutOfSpace)), .noSpace)
        XCTAssertEqual(LogBuildFailure.of(NSError(domain: NSPOSIXErrorDomain, code: 28)), .noSpace)
        XCTAssertEqual(LogBuildFailure.of(CocoaError(.fileWriteNoPermission)), .notWritten)
        XCTAssertEqual(LogBuildFailure.of(LogBuildFailure.empty), .empty)
    }

    /// The work here ignores cancellation, as a running SQLite statement does.
    func testTheDeadlineHoldsAgainstWorkThatDoesNotStop() async {
        let started = Date()
        let answer: Int? = await withinSeconds(0.2) {
            await Task.detached { usleep(2_000_000) }.value
            return 1
        }
        XCTAssertNil(answer)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.5)
        let quick: Int? = await withinSeconds(5) { 7 }
        XCTAssertEqual(quick, 7)
    }

    func testCancellingTheWaitEndsIt() async {
        let task = Task { () -> Int? in
            await withinSeconds(30) { await Task.detached { usleep(2_000_000) }.value; return 1 }
        }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let started = Date()
        task.cancel()
        let answer = await task.value
        XCTAssertNil(answer)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    }
}
