import XCTest
@testable import StrandAnalytics

final class StageRunSmoothingTests: XCTestCase {
    private func r(_ s: String, _ a: Double, _ b: Double) -> StageRunSmoothing.Run { .init(stage: s, start: a, end: b) }

    func testShortFragmentIsAbsorbedIntoLongerNeighbour() {
        let out = StageRunSmoothing.smooth([r("light", 0, 600), r("rem", 600, 630), r("deep", 630, 900)], minDuration: 90)
        // The 30 s REM flicker joins the longer light run before it.
        XCTAssertEqual(out, [r("light", 0, 630), r("deep", 630, 900)])
    }

    func testSameStageRunsAcrossASeamCoalesce() {
        let out = StageRunSmoothing.smooth([r("deep", 0, 300), r("deep", 300, 600), r("rem", 600, 900)], minDuration: 90)
        XCTAssertEqual(out, [r("deep", 0, 600), r("rem", 600, 900)])
    }

    func testEveryRunClearsTheThresholdAndTheSpanIsKept() {
        var runs: [StageRunSmoothing.Run] = []
        let stages = ["light", "rem", "deep", "wake"]
        for i in 0..<60 { runs.append(r(stages[i % 4], Double(i * 30), Double(i * 30 + 30))) }
        let out = StageRunSmoothing.smooth(runs, minDuration: 90)
        XCTAssertTrue(out.allSatisfy { $0.duration >= 90 })
        XCTAssertEqual(out.first?.start, 0)
        XCTAssertEqual(out.last?.end, 1800)
    }

    func testTwoRunsArePassedThrough() {
        let two = [r("light", 0, 30), r("deep", 30, 60)]
        XCTAssertEqual(StageRunSmoothing.smooth(two, minDuration: 90), two)
    }
}
