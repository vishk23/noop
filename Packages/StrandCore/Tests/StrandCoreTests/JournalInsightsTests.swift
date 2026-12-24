import XCTest
@testable import StrandCore
import WhoopStore

final class JournalInsightsTests: XCTestCase {

    private func row(_ id: String, _ outcome: String, delta: Double, shown: Bool = true, stage: String = "tendency",
                     d: Double = 0.5, kind: String = "occurrence") -> BehaviourEffectRow {
        BehaviourEffectRow(behaviourId: id, outcome: outcome, kind: kind, window: "90", lag: 1, nWith: 8, nWithout: 20,
                           delta: delta, adjustedDelta: delta, cohensD: d, p: 0.05, stage: stage, shown: shown,
                           computedDay: "2026-12-07")
    }

    func testCardsSplitByWhatIsBetterForEachOutcome() {
        let rows = [
            row("alcohol", "recovery", delta: -8, stage: "clear", d: 0.9),
            row("magnesium", "hrv", delta: 4),
            row("sauna", "rhr", delta: -2),           // a lower resting pulse helps
            row("caffeine_late", "rhr", delta: 3),     // a higher one holds back
            row("reading", "recovery", delta: 2, shown: false),
            row("alcohol", "mood", delta: -0.4),
            row("meditation", "tension", delta: -0.5), // less tension helps
        ]
        let body = JournalInsights.cards(rows, feelings: false)
        XCTAssertEqual(body.helps.map(\.behaviourId), ["magnesium", "sauna"])
        XCTAssertEqual(body.holdsBack.map(\.behaviourId), ["alcohol", "caffeine_late"])
        let feelings = JournalInsights.cards(rows, feelings: true)
        XCTAssertEqual(feelings.helps.map(\.behaviourId), ["meditation"])
        XCTAssertEqual(feelings.holdsBack.map(\.behaviourId), ["alcohol"])
    }

    func testCoachLinesLeavePrivateEntriesOutAndPutClearFirst() {
        let rows = [
            row("magnesium", "hrv", delta: 4),
            row("alcohol", "recovery", delta: -8, stage: "clear", d: 0.9),
            row("pain_relief", "rhr", delta: 3),
            row("sauna", "recovery", delta: 2, shown: false),
        ]
        let lines = JournalInsights.coachLines(rows, name: { $0 }, allowed: { $0 != "pain_relief" }, limit: 5)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("alcohol: next-morning Charge 8.0 lower"))
        XCTAssertTrue(lines[1].contains("overnight HRV 4.0 ms higher"))
    }

    func testProgressPrefersTheChargeComparison() {
        var a = row("alcohol", "hrv", delta: 0, shown: false, stage: "collecting")
        a.daysToNextStage = 1; a.needsSide = "with"
        var b = row("alcohol", "recovery", delta: 0, shown: false, stage: "collecting")
        b.daysToNextStage = 3; b.needsSide = "without"
        var c = row("sauna", "recovery", delta: 0, shown: false, stage: "tendency")
        c.daysToNextStage = 2; c.needsSide = "with"
        var unchanged = row("single", "recovery", delta: 0, shown: false, stage: "collecting")
        unchanged.daysToNextStage = 5; unchanged.needsSide = "without"; unchanged.unchanged30 = true
        let progress = JournalInsights.progress([a, b, c, unchanged])
        XCTAssertEqual(progress, [
            .init(behaviourId: "sauna", nextStage: "clear", daysNeeded: 2, side: "with"),
            .init(behaviourId: "alcohol", nextStage: "tendency", daysNeeded: 3, side: "without"),
        ])
    }

    func testHints() {
        var weekday = row("alcohol", "recovery", delta: -5); weekday.weekdayShare = 0.8
        var carried = row("magnesium", "recovery", delta: 3); carried.carriedShare = 0.6
        var same = row("single", "recovery", delta: 0, shown: false); same.unchanged30 = true
        let hints = JournalInsights.hints([weekday, carried, same], dailyQuestionCount: 18,
                                          lastAnsweredDay: "2026-11-20", today: "2026-12-07")
        XCTAssertEqual(hints, [.welcomeBack, .manyQuestions(18), .weekdayPattern("alcohol"),
                               .mostlyCarried("magnesium"), .unchanged("single")])
        XCTAssertEqual(JournalInsights.hints([], dailyQuestionCount: 5, lastAnsweredDay: "2026-12-05",
                                             today: "2026-12-07"), [])
    }

    func testHintsStayShort() {
        var rows: [BehaviourEffectRow] = []
        for id in ["a", "b", "c"] { var r = row(id, "recovery", delta: -5); r.weekdayShare = 0.8; rows.append(r) }
        for id in ["x", "y", "z"] { var r = row(id, "recovery", delta: 0, shown: false); r.unchanged30 = true; rows.append(r) }
        let hints = JournalInsights.hints(rows, dailyQuestionCount: 5, lastAnsweredDay: nil, today: "2026-12-07")
        XCTAssertEqual(hints, [.weekdayPattern("a"), .weekdayPattern("b"), .unchangedSeveral(3)])
    }

    func testWeekSummary() {
        let obs = [
            JournalObservation(day: "2026-12-01", behaviourId: "mood", answer: nil, scale: 4, provenance: .wearer),
            JournalObservation(day: "2026-12-02", behaviourId: "mood", answer: nil, scale: 2, provenance: .wearer),
            JournalObservation(day: "2026-12-01", behaviourId: "caffeine", answer: true, amount: 160, unit: "mg",
                               provenance: .wearer),
            JournalObservation(day: "2026-12-03", behaviourId: "caffeine", answer: true, amount: 80, unit: "mg",
                               provenance: .wearer),
            JournalObservation(day: "2026-12-03", behaviourId: "alcohol", answer: true, amount: 2, provenance: .wearer),
            JournalObservation(day: "2026-11-20", behaviourId: "alcohol", answer: true, provenance: .wearer),
        ]
        let week = JournalInsights.week(to: "2026-12-07", observations: obs,
                                        effects: [row("alcohol", "recovery", delta: -6)])
        XCTAssertEqual(week.from, "2026-12-01")
        XCTAssertEqual(week.daysAnswered, 3)
        XCTAssertEqual(week.moodAverage, 3)
        XCTAssertEqual(week.totals.first, .init(behaviourId: "caffeine", days: 2, amount: 240, unit: "mg"))
        XCTAssertEqual(week.highlight?.behaviourId, "alcohol")
    }

    func testImportAndCatalogueHintsComeFirstAndLeastDifferenceSortsTheQuestions() {
        let hints = JournalInsights.hints([], dailyQuestionCount: 20, lastAnsweredDay: nil, today: "2026-12-07",
                                          unsortedCount: 3, newInCatalogue: 12)
        XCTAssertEqual(hints, [.unsorted(3), .newInCatalogue(12), .manyQuestions(20)])

        func row(_ id: String, d: Double?, unchanged: Bool = false) -> BehaviourEffectRow {
            BehaviourEffectRow(behaviourId: id, outcome: "recovery", kind: "occurrence", window: "all", lag: 0,
                               nWith: 10, nWithout: 10, cohensD: d, stage: "tendency", shown: true,
                               unchanged30: unchanged, computedDay: "2026-12-07")
        }
        let order = JournalInsights.leastDifferenceFirst(
            ["alcohol", "sauna", "single", "reading", "outdoors"],
            rows: [row("alcohol", d: -0.8), row("sauna", d: 0.1), row("single", d: nil, unchanged: true),
                   row("outdoors", d: 0.3)])
        XCTAssertEqual(order, ["single", "sauna", "outdoors", "alcohol", "reading"])
    }
}
