import XCTest
@testable import StrandAnalytics

/// `SimilarDays` on synthetic histories whose answer is known.
final class SimilarDaysTests: XCTestCase {
    private let dims = [SimilarDays.Dimension("sleepMin"), SimilarDays.Dimension("hrv"),
                        SimilarDays.Dimension("bedtime", period: 1440)]

    /// A deterministic spread of ordinary days: sleep 380...480 min, HRV 40...70, bedtime 22:30...23:30.
    private func ordinary(_ n: Int) -> [SimilarDays.Row] {
        (0..<n).map { i in
            let a = Double((i * 37) % 101) / 100
            let b = Double((i * 53) % 97) / 96
            let c = Double((i * 29) % 89) / 88
            return SimilarDays.Row(key: "d\(i)", values: [380 + 100 * a, 40 + 30 * b, 1350 + 60 * c])
        }
    }

    func testTheClosestRowsAreTheOnesBuiltToBeClose() {
        var history = ordinary(80)
        // Eight short nights with a low HRV and a late bedtime, unlike every ordinary day.
        for i in 0..<8 {
            history.append(.init(key: "short\(i)", values: [300 + Double(i), 28 + Double(i % 3), 1470 + Double(i)]))
        }
        let target = SimilarDays.Row(key: "today", values: [303, 29, 1472])
        let found = SimilarDays.neighbors(of: target, in: history, dimensions: dims,
                                          spreads: SimilarDays.spreads(history, dimensions: dims), limit: 8)
        XCTAssertEqual(Set(found.map(\.key)), Set((0..<8).map { "short\($0)" }))
    }

    func testABedtimeAcrossMidnightIsClose() throws {
        let history = ordinary(80)
        let spreads = SimilarDays.spreads(history, dimensions: dims)
        let late = SimilarDays.Row(key: "a", values: [420, 55, 1435])   // 23:55
        let early = SimilarDays.Row(key: "b", values: [420, 55, 5])     // 00:05
        let noon = SimilarDays.Row(key: "c", values: [420, 55, 720])
        let near = try XCTUnwrap(SimilarDays.distance(late, early, dimensions: dims, spreads: spreads))
        let far = try XCTUnwrap(SimilarDays.distance(late, noon, dimensions: dims, spreads: spreads))
        XCTAssertLessThan(near.value, 1)
        XCTAssertGreaterThan(far.value, 5)
    }

    func testEachFigureCountsInItsOwnSpreadNotItsUnit() throws {
        // Steps vary by thousands, HRV by a few: a difference of one spread weighs the same in each.
        let d = [SimilarDays.Dimension("steps"), SimilarDays.Dimension("hrv")]
        let history = (0..<60).map { i -> SimilarDays.Row in
            let steps: Double = 8000 + Double((i * 41) % 61 - 30) * 100
            let hrv: Double = 50 + Double((i * 13) % 11 - 5)
            return SimilarDays.Row(key: "d\(i)", values: [steps, hrv])
        }
        let spreads = SimilarDays.spreads(history, dimensions: d)
        let base = SimilarDays.Row(key: "x", values: [8000, 50])
        let moreSteps = SimilarDays.Row(key: "y", values: [8000 + spreads[0]!, 50])
        let moreHRV = SimilarDays.Row(key: "z", values: [8000, 50 + spreads[1]!])
        let a = try XCTUnwrap(SimilarDays.distance(base, moreSteps, dimensions: d, spreads: spreads, minimumShared: 2))
        let b = try XCTUnwrap(SimilarDays.distance(base, moreHRV, dimensions: d, spreads: spreads, minimumShared: 2))
        XCTAssertEqual(a.value, b.value, accuracy: 1e-9)
    }

    func testMissingFiguresAreLeftOutAndTooFewSharedGiveNoDistance() {
        let history = ordinary(80)
        let spreads = SimilarDays.spreads(history, dimensions: dims)
        let partial = SimilarDays.Row(key: "p", values: [420, nil, 1380])
        let full = SimilarDays.Row(key: "f", values: [420, 10, 1380])
        XCTAssertEqual(SimilarDays.distance(partial, full, dimensions: dims, spreads: spreads, minimumShared: 2)?.value ?? -1,
                       0, accuracy: 1e-9, "the HRV only one row has is not counted")
        XCTAssertNil(SimilarDays.distance(partial, full, dimensions: dims, spreads: spreads, minimumShared: 3))
    }

    func testNothingShowsBeforeSixtyDaysOrWithFewerThanEightGoodNeighbours() {
        let target = SimilarDays.Row(key: "today", values: [430, 55, 1380])
        XCTAssertTrue(SimilarDays.goodNeighbors(of: target, in: ordinary(59), dimensions: dims).isEmpty)
        XCTAssertFalse(SimilarDays.goodNeighbors(of: target, in: ordinary(200), dimensions: dims).isEmpty)
        // A day unlike all others has no good neighbours, however long the history.
        let odd = SimilarDays.Row(key: "odd", values: [120, 15, 600])
        XCTAssertTrue(SimilarDays.goodNeighbors(of: odd, in: ordinary(200), dimensions: dims).isEmpty)
    }

    func testOutcomesCountWhatCameAfterEachNeighbourOnce() throws {
        let neighbors = ["a", "b", "c", "d"].map { SimilarDays.Neighbor(key: $0, distance: 0.5, shared: 3) }
        let journal: [String: [String]] = ["a": ["alcohol", "alcohol"], "b": ["alcohol", "late meal"], "c": ["late meal"]]
        let result = SimilarDays.outcomes(of: neighbors) { journal[$0] ?? [] }
        XCTAssertEqual(result.counted, 3, "a neighbour without a journal entry is not counted")
        XCTAssertEqual(result.outcomes, [.init(label: "alcohol", count: 2), .init(label: "late meal", count: 2)])
        let charge: [String: Double] = ["a": 40, "b": 60]
        let mean = try XCTUnwrap(SimilarDays.mean(of: neighbors) { charge[$0] })
        XCTAssertEqual(mean.mean, 50)
        XCTAssertEqual(mean.count, 2)
    }

    // MARK: Edge cases

    func testASpreadNeedsFiveValuesAndSomeVariation() {
        let d = [SimilarDays.Dimension("a"), SimilarDays.Dimension("b"), SimilarDays.Dimension("c")]
        let rows = (0..<4).map { SimilarDays.Row(key: "r\($0)", values: [Double($0), 5, nil]) }
            + [SimilarDays.Row(key: "r4", values: [4, 5, 1])]
        let spreads = SimilarDays.spreads(rows, dimensions: d)
        XCTAssertNotNil(spreads[0], "five varying values have a spread")
        XCTAssertNil(spreads[1], "five equal values have none: no figure can be measured against it")
        XCTAssertNil(spreads[2], "one value has none")
    }

    func testAFewOddDaysDoNotWidenTheSpread() {
        let d = [SimilarDays.Dimension("x")]
        let calm = (0..<40).map { SimilarDays.Row(key: "c\($0)", values: [Double(100 + $0 % 5)]) }
        let odd = (0..<3).map { SimilarDays.Row(key: "o\($0)", values: [Double(1000 * ($0 + 1))]) }
        let without = SimilarDays.spreads(calm, dimensions: d)[0]!
        let with = SimilarDays.spreads(calm + odd, dimensions: d)[0]!
        XCTAssertLessThan(with, without * 1.5, "the median absolute deviation is robust to outliers")
    }

    func testTheCircularSpreadAroundMidnightIsNarrow() {
        let d = [SimilarDays.Dimension("bed", period: 1440)]
        let rows = [1420.0, 1430, 1435, 5, 10, 20, 1425, 15].enumerated().map { SimilarDays.Row(key: "\($0.offset)", values: [$0.element]) }
        let spread = try! XCTUnwrap(SimilarDays.spreads(rows, dimensions: d)[0])
        XCTAssertLessThan(spread, 40, "bedtimes from 23:40 to 00:20 are about twenty minutes apart, not twelve hours")
    }

    func testWrappedAndCircularMeanHelpers() {
        XCTAssertEqual(SimilarDays.wrapped(1430, period: 1440), -10, accuracy: 1e-9)
        XCTAssertEqual(SimilarDays.wrapped(-1430, period: 1440), 10, accuracy: 1e-9)
        XCTAssertEqual(SimilarDays.wrapped(30, period: 1440), 30, accuracy: 1e-9)
        let mean = SimilarDays.circularMean([1430, 10], period: 1440)
        XCTAssertTrue(mean < 1 || mean > 1439, "the mean of 23:50 and 00:10 is midnight, got \(mean)")
        XCTAssertEqual(SimilarDays.median([3, 1, 2]), 2)
        XCTAssertEqual(SimilarDays.median([4, 1, 2, 3]), 2.5)
        XCTAssertEqual(SimilarDays.median([]), 0)
    }

    func testNeighboursNeverIncludeTheTargetOrExcludedRowsAndTiesReadTheSameEachTime() {
        let history = ordinary(80)
        let spreads = SimilarDays.spreads(history, dimensions: dims)
        let target = history[10]
        let twins = [SimilarDays.Row(key: "zz", values: target.values), SimilarDays.Row(key: "aa", values: target.values)]
        let found = SimilarDays.neighbors(of: target, in: history + twins, dimensions: dims, spreads: spreads, limit: 5,
                                          exclude: { $0.key == "d11" })
        XCTAssertFalse(found.contains { $0.key == target.key })
        XCTAssertFalse(found.contains { $0.key == "d11" })
        XCTAssertEqual(Array(found.prefix(2).map(\.key)), ["aa", "zz"], "equal distances sort by key")
        XCTAssertEqual(found.first?.distance ?? -1, 0, accuracy: 1e-12)
        XCTAssertEqual(found, SimilarDays.neighbors(of: target, in: history + twins, dimensions: dims, spreads: spreads,
                                                    limit: 5, exclude: { $0.key == "d11" }))
    }

    func testAHeavierWeightMakesItsFigureCountMore() {
        let history = ordinary(80)
        let light = [SimilarDays.Dimension("sleepMin", weight: 1), SimilarDays.Dimension("hrv", weight: 1),
                     SimilarDays.Dimension("bedtime", period: 1440)]
        let heavy = [SimilarDays.Dimension("sleepMin", weight: 5), SimilarDays.Dimension("hrv", weight: 1),
                     SimilarDays.Dimension("bedtime", period: 1440)]
        let spreads = SimilarDays.spreads(history, dimensions: light)
        let a = SimilarDays.Row(key: "a", values: [400, 55, 1380])
        let offSleep = SimilarDays.Row(key: "b", values: [400 + spreads[0]! * 2, 55, 1380])
        let dl = SimilarDays.distance(a, offSleep, dimensions: light, spreads: spreads)!.value
        let dh = SimilarDays.distance(a, offSleep, dimensions: heavy, spreads: spreads)!.value
        XCTAssertGreaterThan(dh, dl)
    }

    func testRowsShorterThanTheDimensionsAreReadWithoutCrashing() {
        let history = ordinary(80)
        let spreads = SimilarDays.spreads(history, dimensions: dims)
        let short = SimilarDays.Row(key: "s", values: [420])
        XCTAssertNil(SimilarDays.distance(short, history[0], dimensions: dims, spreads: spreads))
        XCTAssertNotNil(SimilarDays.distance(short, history[0], dimensions: dims, spreads: spreads, minimumShared: 1))
        XCTAssertTrue(SimilarDays.neighbors(of: short, in: [], dimensions: dims, spreads: spreads).isEmpty)
    }

    func testGoodNeighboursNeedEightWithinOneSpread() {
        // Sixty scattered days plus seven close twins: one short of eight, so nothing shows.
        var history = ordinary(60).map { SimilarDays.Row(key: $0.key, values: [$0.values[0]! * 3, $0.values[1]! * 3, $0.values[2]]) }
        let target = SimilarDays.Row(key: "t", values: [100, 10, 600])
        history += (0..<7).map { SimilarDays.Row(key: "twin\($0)", values: [100 + Double($0), 10, 600]) }
        XCTAssertTrue(SimilarDays.goodNeighbors(of: target, in: history, dimensions: dims).isEmpty)
        history.append(SimilarDays.Row(key: "twin7", values: [101, 10, 601]))
        let found = SimilarDays.goodNeighbors(of: target, in: history, dimensions: dims)
        XCTAssertEqual(found.count, 8)
        XCTAssertTrue(found.allSatisfy { $0.key.hasPrefix("twin") && $0.distance <= SimilarDays.goodDistance })
    }

    func testOutcomesAndMeanOfNothing() {
        XCTAssertNil(SimilarDays.mean(of: []) { _ in 1 })
        let none = SimilarDays.outcomes(of: []) { _ in ["x"] }
        XCTAssertEqual(none.counted, 0)
        XCTAssertTrue(none.outcomes.isEmpty)
        let n = [SimilarDays.Neighbor(key: "a", distance: 0.1, shared: 3)]
        XCTAssertNil(SimilarDays.mean(of: n) { _ in nil })
    }
}
