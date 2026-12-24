import XCTest
@testable import StrandAnalytics

/// The formulas behind "What went together", checked two ways: against answers worked out independently (textbook
/// critical values and a separate numerical integration of Student's t), and against made-up journals with a known
/// truth, where a link that is there must be found and one that is not must not be claimed.
final class JournalEffectFormulaTests: XCTestCase {

    // MARK: - Helpers

    /// SplitMix64, so every made-up journal is the same on every run.
    private struct Draw {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
        mutating func gauss(_ mean: Double, _ sd: Double) -> Double {
            let u = max(next(), 1e-12), v = next()
            return mean + sd * (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }

    /// Consecutive days from Monday 2026-01-05.
    private func days(_ n: Int) -> [String] {
        (0..<n).map { CorrelationEngine.shiftDay("2026-01-05", by: $0)! }
    }

    private func shift(_ day: String, _ n: Int) -> String { CorrelationEngine.shiftDay(day, by: n)! }

    private func variance(_ v: [Double]) -> Double {
        let m = v.reduce(0, +) / Double(v.count)
        return v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count - 1)
    }

    private func welch(_ a: [Double], _ b: [Double]) -> Double {
        BehaviorInsights.welchP(m1: a.reduce(0, +) / Double(a.count), v1: variance(a), n1: a.count,
                                m2: b.reduce(0, +) / Double(b.count), v2: variance(b), n2: b.count)
    }

    // MARK: - Known answers

    /// Five days against five with the same spread: Welch's test is Student's t with 8 degrees of freedom, whose
    /// two-sided 5 % critical value is 2.306. The normal curve would put that difference at p 0.021, which is how
    /// a handful of days came to look more certain than they were.
    func testWelchOnFiveAgainstFiveUsesStudentsT() {
        let without = (1...5).map(Double.init)
        XCTAssertEqual(welch(without.map { $0 + 2.306004 }, without), 0.05, accuracy: 0.0005)
        XCTAssertEqual(welch(without.map { $0 + 2 }, without), 0.080516, accuracy: 0.0005)
    }

    /// Unequal spreads and sizes: the degrees of freedom follow Welch–Satterthwaite (4.29 here).
    func testWelchWithUnequalSpreadsUsesWelchSatterthwaite() {
        XCTAssertEqual(welch([3, 5, 6, 9, 12], [4, 5, 5, 6, 6, 7, 5, 6, 4, 5]), 0.346627, accuracy: 0.001)
    }

    /// Many days: Student's t and the normal curve agree, so large journals keep their numbers.
    func testWelchOnManyDaysMatchesTheNormalCurve() {
        // 200 against 200 with spread 1: t = 1.96 · (se 0.1) / 0.1.
        let base = (0..<200).map { Double($0 % 2 == 0 ? 1 : -1) * (199.0 / 200).squareRoot() }
        let p = welch(base.map { $0 + 0.196 }, base)
        XCTAssertEqual(p, 0.0507, accuracy: 0.002)
    }

    func testCohensDUsesThePooledSpread() throws {
        let e = try XCTUnwrap(BehaviorInsights.effect(
            behaviorDays: Set(days(5)), controlDays: Set(days(15).suffix(10)),
            outcomeByDay: Dictionary(uniqueKeysWithValues: zip(days(15), [3, 5, 6, 9, 12, 4, 5, 5, 6, 6, 7, 5, 6, 4, 5])),
            behavior: "b", outcome: "o"))
        XCTAssertEqual(e.delta, 7 - 5.3, accuracy: 1e-9)
        XCTAssertEqual(e.cohensD, 0.804142, accuracy: 1e-5)
    }

    /// The corrected p-values of one family, as R's `p.adjust(method = "BH")` gives them.
    func testFamilyCorrectionMatchesBenjaminiHochberg() {
        let q = SignificanceRule.adjusted([0.01, 0.04, 0.03, 0.005])
        for (got, want) in zip(q, [0.02, 0.04, 0.04, 0.02]) { XCTAssertEqual(got, want, accuracy: 1e-12) }
    }

    /// The fit behind the adjusted difference and the amount: slope, and its p from Student's t with n − k degrees
    /// of freedom (here 12 weekdays compared on the same day, so no weekend column: intercept and slope, 10 degrees).
    /// The normal curve would say 0.00002.
    func testTheFitsSlopeAndItsPAreTheTextbookOnes() throws {
        let weekdays = ["05", "06", "07", "08", "09", "12", "13", "14", "15", "16", "19", "20"].map { "2026-01-\($0)" }
        let x: [Double] = [0, 1, 0, 1, 1, 0, 0, 1, 0, 1, 1, 0]
        let y: [Double] = [60, 55, 63, 57, 52, 61, 58, 54, 62, 59, 56, 60]
        let fit = try XCTUnwrap(JournalEffectEngine.fitWithCovariates(primary: x, outcome: y, days: weekdays, lag: 0,
                                                                     outcomeKey: "mood", input: .init()))
        XCTAssertEqual(fit.slope, -5.166667, accuracy: 1e-5)
        XCTAssertEqual(fit.p ?? 1, 0.0017538, accuracy: 0.00005)
    }

    /// The engine's own day arithmetic agrees with the calendar's on every day from 1999 to 2041 (leap days,
    /// century 2000, month and year ends), for shifts both ways and for the weekday.
    func testDayArithmeticMatchesTheCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var day = "1999-12-25"
        while day < "2041-01-05" {
            for n in [-400, -2, -1, 1, 2, 31, 366] {
                XCTAssertEqual(JournalEffectEngine.add(day, n), CorrelationEngine.shiftDay(day, by: n), "\(day) \(n)")
            }
            let parts = day.split(separator: "-").map { Int($0)! }
            let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
            let w = calendar.component(.weekday, from: date)
            XCTAssertEqual(JournalEffectEngine.weekday(day), w == 1 ? 7 : w - 1, day)
            day = CorrelationEngine.shiftDay(day, by: 1)!
        }
        XCTAssertNil(JournalEffectEngine.weekday("2026-1-5"))
        XCTAssertEqual(JournalEffectEngine.add("not a day", 1), "not a day")
    }

    // MARK: - Made-up journals with a known truth

    /// With no link at all, a comparison may come out below p 0.1 on about one pair in ten, and that is what the
    /// threshold promises. Taking the better of two mornings without paying for the choice nearly doubled it.
    /// And the family's correction lets next to nothing through as clear.
    func testWithNoLinkTheRatesAreTheOnesTheThresholdsPromise() {
        var draw = Draw(state: 7)
        let ds = days(120)
        var input = JournalEffectEngine.Input()
        input.outcomes["recovery"] = Dictionary(uniqueKeysWithValues: ds.map { ($0, draw.gauss(60, 10)) })
        for b in 0..<400 {
            input.answers["b\(b)"] = Dictionary(uniqueKeysWithValues: ds.map { ($0, draw.next() < 0.35) })
        }
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
            .filter { $0.kind == "occurrence" && $0.p != nil }
        XCTAssertEqual(rows.count, 400)
        let belowTen = Double(rows.filter { $0.p! < 0.1 }.count) / Double(rows.count)
        XCTAssertEqual(belowTen, 0.10, accuracy: 0.035, "share of no-link pairs below p 0.1")
        XCTAssertLessThanOrEqual(rows.filter { $0.stage == "clear" }.count, 2)
        // A tendency is corrected too, only more loosely than "clear": nearly nothing of the 400 is shown.
        XCTAssertLessThanOrEqual(rows.filter(\.shown).count, 2, "no-link pairs shown as a tendency")
    }

    /// A real link on few days still shows as a first tendency once the correction lets it through.
    func testARealLinkOnFewDaysShowsAsATendency() throws {
        var draw = Draw(state: 9)
        let ds = days(40)
        var input = JournalEffectEngine.Input()
        let answers = Dictionary(uniqueKeysWithValues: ds.enumerated().map { ($1, $0 % 5 == 0) })
        input.answers["alcohol"] = answers
        input.outcomes["hrv"] = Dictionary(uniqueKeysWithValues: ds.map { d in
            (d, 70 + draw.gauss(0, 4) - (answers[shift(d, -1)] == true ? 9 : 0))
        })
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "occurrence" && $0.outcome == "hrv" })
        XCTAssertEqual(row.stage, "tendency")
        XCTAssertTrue(row.shown)
        XCTAssertLessThan(row.delta ?? 0, -5)
    }

    /// A link two mornings later is found there, with its size and sign.
    func testALinkTwoMorningsLaterIsFoundAtTheSecondMorning() throws {
        var draw = Draw(state: 3)
        let ds = days(120)
        var input = JournalEffectEngine.Input()
        let answers = Dictionary(uniqueKeysWithValues: ds.map { ($0, draw.next() < 0.3) })
        input.answers["hard_hike"] = answers
        input.outcomes["hrv"] = Dictionary(uniqueKeysWithValues: ds.map { d in
            (d, 70 + draw.gauss(0, 4) - (answers[shift(d, -2)] == true ? 8 : 0))
        })
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "occurrence" && $0.outcome == "hrv" })
        XCTAssertEqual(row.lag, 2)
        XCTAssertEqual(row.delta ?? 0, -8, accuracy: 1.5)
        XCTAssertEqual(row.stage, "clear")
    }

    /// The day's training makes a sauna more likely and lowers the next morning's HRV; the sauna itself changes
    /// nothing. The plain difference blames the sauna, the adjusted one does not.
    func testTheDaysTrainingIsTakenOutOfTheComparison() throws {
        var draw = Draw(state: 21)
        let ds = days(150)
        var input = JournalEffectEngine.Input()
        var sauna: [String: Bool] = [:], hrv: [String: Double] = [:]
        for d in ds {
            let hard = draw.next() < 0.4
            input.strainByDay[d] = (hard ? 16 : 8) + draw.gauss(0, 1)
            sauna[d] = draw.next() < (hard ? 0.6 : 0.15)
        }
        for d in ds.dropFirst() { hrv[d] = 75 - 1.2 * (input.strainByDay[shift(d, -1)]! - 10) + draw.gauss(0, 3) }
        input.answers["sauna"] = sauna
        input.outcomes["hrv"] = hrv
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "occurrence" && $0.outcome == "hrv" })
        XCTAssertLessThan(row.delta ?? 0, -3, "the plain difference carries the training")
        XCTAssertEqual(row.adjustedDelta ?? 99, 0, accuracy: 1.5)
    }

    /// Friday and Saturday evenings go before a better morning whatever is done on them (no alarm). A habit that
    /// falls mostly on those evenings and changes nothing must not keep that lift once the weekend is taken out.
    func testAWeekendEveningIsFridayOrSaturday() throws {
        var draw = Draw(state: 11)
        let ds = days(140)
        var input = JournalEffectEngine.Input()
        var answers: [String: Bool] = [:], hrv: [String: Double] = [:]
        func freeMorningAfter(_ evening: String) -> Bool { [5, 6].contains(JournalEffectEngine.weekday(evening)!) }
        for d in ds { answers[d] = draw.next() < (freeMorningAfter(d) ? 0.7 : 0.1) }
        for d in ds.dropFirst() { hrv[d] = 70 + (freeMorningAfter(shift(d, -1)) ? 8 : 0) + draw.gauss(0, 3) }
        input.answers["night_out"] = answers
        input.outcomes["hrv"] = hrv
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        let row = try XCTUnwrap(rows.first { $0.kind == "occurrence" && $0.outcome == "hrv" && $0.lag == 1 })
        XCTAssertGreaterThan(row.delta ?? 0, 3, "the plain difference carries the free morning")
        XCTAssertEqual(row.adjustedDelta ?? 99, 0, accuracy: 1.5)
    }

    /// "How well I slept", answered for day D, describes the night that ends on D + 1: the night the strap measured
    /// for that same morning. It is an outcome, never a cause of the body's measures.
    func testFeltSleepIsNeverACause() {
        var draw = Draw(state: 5)
        let ds = days(90)
        var input = JournalEffectEngine.Input()
        let recovery = Dictionary(uniqueKeysWithValues: ds.map { ($0, draw.gauss(60, 12)) })
        input.outcomes["recovery"] = recovery
        input.answers["sleep_quality_felt.high"] = Dictionary(uniqueKeysWithValues: ds.dropLast().map { d in
            (d, (recovery[shift(d, 1)] ?? 0) > 60)
        })
        input.feelingKeys = ["sleep_quality_felt.high"]
        let rows = JournalEffectEngine.rows(input, window: "all", from: nil, today: ds.last!)
        XCTAssertFalse(rows.contains { $0.behaviourId.hasPrefix("sleep_quality_felt") })
    }
}
