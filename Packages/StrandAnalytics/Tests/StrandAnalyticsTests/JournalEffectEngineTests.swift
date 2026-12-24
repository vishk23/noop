import XCTest
@testable import StrandAnalytics

final class JournalEffectEngineTests: XCTestCase {

    private func days(_ n: Int, from start: String = "2026-01-05") -> [String] {
        (0..<n).map { CorrelationEngine.shiftDay(start, by: $0)! }
    }

    /// A small deterministic wobble so the groups have a spread.
    private func noise(_ i: Int) -> Double { Double((i * 37) % 11) - 5 }

    /// Alcohol on every third day lowers the next morning's charge by 10.
    private func alcoholInput(count: Int = 90) -> (JournalEffectEngine.Input, [String]) {
        let ds = days(count)
        var input = JournalEffectEngine.Input()
        var answers: [String: Bool] = [:]
        var recovery: [String: Double] = [:]
        for (i, d) in ds.enumerated() { answers[d] = i % 3 == 0 }
        for (i, d) in ds.enumerated() {
            let prior = i > 0 ? ds[i - 1] : nil
            let drank = prior.flatMap { answers[$0] } ?? false
            recovery[d] = 60 + noise(i) - (drank ? 10 : 0)
            input.strainByDay[d] = 10 + Double(i % 5)
            input.sleepMinutesByDay[d] = 420 + Double((i * 13) % 40)
        }
        input.answers["alcohol"] = answers
        input.outcomes["recovery"] = recovery
        return (input, ds)
    }

    func testOccurrenceFindsTheNextMorningDropAsClear() throws {
        let (input, ds) = alcoholInput()
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.behaviourId == "alcohol" && $0.outcome == "recovery" && $0.kind == "occurrence" })
        XCTAssertEqual(row.lag, 1)
        XCTAssertEqual(row.delta ?? 0, -10, accuracy: 1.5)
        XCTAssertEqual(row.adjustedDelta ?? 0, -10, accuracy: 2)
        XCTAssertEqual(row.stage, "clear")
        XCTAssertTrue(row.shown)
        XCTAssertNil(row.daysToNextStage)
    }

    func testFewDaysStayCollectingWithTheMissingCount() throws {
        var (input, ds) = alcoholInput(count: 9)
        input.answers["alcohol"] = Dictionary(uniqueKeysWithValues: ds.enumerated().map { ($1, $0 == 0 || $0 == 4) })
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.outcome == "recovery" && $0.kind == "occurrence" })
        XCTAssertEqual(row.stage, "collecting")
        XCTAssertEqual(row.needsSide, "with")
        XCTAssertEqual(row.daysToNextStage, JournalEffectEngine.tendencyPairs - row.nWith)
        XCTAssertFalse(row.shown)
    }

    func testAmountGivesTheChangePerUnitPulledTowardsThePrior() throws {
        let ds = days(80)
        var input = JournalEffectEngine.Input()
        var answers: [String: Bool] = [:], amounts: [String: Double] = [:], recovery: [String: Double] = [:]
        for (i, d) in ds.enumerated() {
            let drinks = i % 2 == 0 ? Double(1 + (i / 2) % 4) : 0
            answers[d] = drinks > 0
            if drinks > 0 { amounts[d] = drinks }
        }
        for (i, d) in ds.enumerated() {
            let prior = i > 0 ? amounts[ds[i - 1]] ?? 0 : 0
            recovery[d] = 65 + noise(i) * 0.5 - 3 * prior
        }
        input.answers["alcohol"] = answers
        input.amounts["alcohol"] = amounts
        input.outcomes["recovery"] = recovery
        input.priors["alcohol"] = ["recovery": -5]
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "amount" && $0.outcome == "recovery" })
        XCTAssertEqual(row.delta ?? 0, -3, accuracy: 0.5)
        let w = Double(row.nWith) / (Double(row.nWith) + JournalEffectEngine.priorWeightDays)
        XCTAssertEqual(row.adjustedDelta ?? 0, w * (row.delta ?? 0) + (1 - w) * -5, accuracy: 1e-9)
    }

    func testTimingComparesLateAgainstEarly() throws {
        let ds = days(60)
        var input = JournalEffectEngine.Input()
        var answers: [String: Bool] = [:], hours: [String: Double] = [:], sleepPerf: [String: Double] = [:]
        for (i, d) in ds.enumerated() {
            answers[d] = true
            hours[d] = i % 2 == 0 ? 4 : 12
        }
        for (i, d) in ds.enumerated() {
            let late = i > 0 && (hours[ds[i - 1]] ?? 12) <= 8
            sleepPerf[d] = 85 + noise(i) * 0.4 - (late ? 8 : 0)
        }
        input.answers["caffeine"] = answers
        input.hoursBeforeSleep["caffeine"] = hours
        input.lateHours["caffeine"] = 8
        input.outcomes["sleep_performance"] = sleepPerf
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "timing" })
        XCTAssertEqual(row.delta ?? 0, -8, accuracy: 1)
        // Every day had caffeine: no occurrence comparison can be made.
        XCTAssertNil(rows.first { $0.kind == "occurrence" }?.p)
    }

    func testSickDaysLeaveOtherComparisonsButTheirOwn() throws {
        var (input, ds) = alcoholInput()
        let sick = Set(ds.prefix(10))
        input.answers["sick"] = Dictionary(uniqueKeysWithValues: ds.map { ($0, sick.contains($0)) })
        input.excludedDays = sick
        input.exclusionKeys = ["sick"]
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let alcohol = try XCTUnwrap(rows.first { $0.behaviourId == "alcohol" && $0.kind == "occurrence" && $0.outcome == "recovery" })
        XCTAssertLessThanOrEqual(alcohol.nWith + alcohol.nWithout, ds.count - 10)
        let sickRow = try XCTUnwrap(rows.first { $0.behaviourId == "sick" && $0.kind == "occurrence" })
        XCTAssertEqual(sickRow.nWith, 10)
    }

    func testFeelingKeysAreNotComparedWithFeelings() {
        var (input, ds) = alcoholInput()
        input.outcomes["mood"] = Dictionary(uniqueKeysWithValues: ds.map { ($0, 3.0) })
        input.answers["tension.high"] = input.answers["alcohol"]
        input.feelingKeys = ["tension.high"]
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        XCTAssertTrue(rows.contains { $0.behaviourId == "alcohol" && $0.outcome == "mood" })
        XCTAssertFalse(rows.contains { $0.behaviourId == "tension.high" && $0.outcome == "mood" })
        XCTAssertTrue(rows.contains { $0.behaviourId == "tension.high" && $0.outcome == "recovery" })
    }

    func testHints() throws {
        var (input, ds) = alcoholInput()
        // Only on Fridays and Saturdays.
        input.answers["alcohol"] = Dictionary(uniqueKeysWithValues: ds.map {
            ($0, [5, 6].contains(JournalEffectEngine.weekday($0)!))
        })
        input.carried["alcohol"] = Set(ds.suffix(60))
        input.answers["single"] = Dictionary(uniqueKeysWithValues: ds.map { ($0, true) })
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let alcohol = try XCTUnwrap(rows.first { $0.behaviourId == "alcohol" })
        XCTAssertEqual(alcohol.weekdayShare ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(alcohol.carriedShare ?? 0, 60.0 / 90.0, accuracy: 1e-9)
        XCTAssertFalse(alcohol.unchanged30)
        // Always yes: nothing to compare, the row says so.
        let single = rows.first { $0.behaviourId == "single" }
        XCTAssertEqual(single?.unchanged30, true)
        XCTAssertEqual(single?.stage, "collecting")
    }

    func testWindowLimitsTheDays() throws {
        let (input, ds) = alcoholInput()
        let rows = JournalEffectEngine.rows(input, window: "90", from: ds[60], today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "occurrence" && $0.outcome == "recovery" })
        XCTAssertLessThanOrEqual(row.nWith + row.nWithout, 30)
        XCTAssertEqual(row.window, "90")
    }

    func testLeastSquaresRecoversKnownCoefficients() throws {
        var x: [[Double]] = [], y: [Double] = []
        for i in 0..<40 {
            let a = Double(i % 7), b = Double((i * 3) % 5)
            x.append([1, a, b]); y.append(2 + 1.5 * a - 0.5 * b)
        }
        let (beta, _) = try XCTUnwrap(JournalEffectEngine.leastSquares(x, y))
        XCTAssertEqual(beta[0], 2, accuracy: 1e-9)
        XCTAssertEqual(beta[1], 1.5, accuracy: 1e-9)
        XCTAssertEqual(beta[2], -0.5, accuracy: 1e-9)
        XCTAssertNil(JournalEffectEngine.invert([[1, 2], [2, 4]]))
    }
}
