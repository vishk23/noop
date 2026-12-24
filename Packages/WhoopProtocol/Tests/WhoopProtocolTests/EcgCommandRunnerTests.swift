import XCTest
@testable import WhoopProtocol

final class EcgCommandRunnerTests: XCTestCase {
    func testAStartListStopsAtTheFirstFailure() {
        var r = EcgCommandRunner()
        r.run(EcgControlPlan.start(wrist: .left), cleanup: false)
        XCTAssertEqual(r.next()?.command.opcode, 123)
        XCTAssertNil(r.next(), "one command is outstanding at a time")
        XCTAssertNil(r.sent(sequence: 9, now: 0))
        XCTAssertNil(r.tick(now: 3.9))
        XCTAssertEqual(r.tick(now: 4), false)
        XCTAssertNil(r.next())
    }

    func testACleanupListTriesEveryStep() {
        var r = EcgCommandRunner()
        r.run(EcgControlPlan.cleanup, cleanup: true)
        var sent: [UInt8] = []
        var verdict: Bool?
        while let step = r.next() {
            XCTAssertTrue(step.cleanup)
            sent.append(step.command.opcode)
            verdict = r.sent(sequence: nil, now: 0)
        }
        XCTAssertEqual(sent, [124, 125, 139])
        XCTAssertEqual(verdict, false)
        XCTAssertNil(r.abort())
    }
}
