import XCTest
import StrandAnalytics
@testable import StrandCore
@testable import WhoopStore

/// The feature library of the hidden pattern search: each derived factor against the wearer's own usual, the
/// conditions and groups, which factors may ever be suggested, what is left out as known, and the weekly cadence.
final class HiddenPatternsPassTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func day(_ i: Int) -> String { WeeklyDigestEngine.addDays("2026-01-01", i) } // a Thursday

    private func row(_ i: Int, sleep: Double? = 420, strain: Double? = 10, exercise: Int? = 1,
                     steps: Int? = 8_000) -> DailyMetric {
        DailyMetric(day: day(i), totalSleepMin: sleep, efficiency: nil, deepMin: sleep.map { $0 * 0.2 }, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: 55, avgHrv: 60, recovery: 60, strain: strain,
                    exerciseCount: exercise, steps: steps)
    }

    /// An onset at 23:00 UTC on day i, or `minutes` later.
    private func onset(_ i: Int, plus minutes: Int = 0) -> Int {
        1_767_225_600 + i * 86_400 + 23 * 3_600 + minutes * 60 // 2026-01-01T00:00Z + i days + 23:00
    }

    private func input(_ rows: [DailyMetric], onsets: [String: Int] = [:], entries: [JournalEntry] = [],
                       through: Int) -> HiddenPatterns.Input {
        HiddenPatternsPass.makeInput(dailyRows: rows, entries: entries, onsets: onsets,
                                     resolved: ["recovery": Dictionary(uniqueKeysWithValues: rows.map { ($0.day, 60.0) })],
                                     through: day(through), calendar: utc)
    }

    func testDaysRunWithoutGapsFromTheFirstRowToTheLastDay() {
        let made = input([row(0), row(5)], through: 9)
        XCTAssertEqual(made.days.count, 10)
        XCTAssertEqual(made.days.first, day(0))
        XCTAssertEqual(made.days.last, day(9))
    }

    func testBedtimeIsLateOrEarlyAgainstTheOwnUsualOfTheNightsBefore() {
        var onsets: [String: Int] = [:]
        for i in 0..<20 { onsets[day(i)] = onset(i) }
        onsets[day(20)] = onset(20, plus: 90)     // 00:30, after midnight
        onsets[day(21)] = onset(21, plus: -60)    // 22:00
        onsets[day(22)] = onset(22, plus: 20)     // 23:20, within the usual
        let made = input((0...22).map { row($0) }, onsets: onsets, through: 22)
        let late = made.features[HiddenPatternsPass.lateBedtime]
        let early = made.features[HiddenPatternsPass.earlyBedtime]
        XCTAssertEqual(late?[day(20)], true, "after midnight is later, not earlier")
        XCTAssertEqual(early?[day(20)], false)
        XCTAssertEqual(early?[day(21)], true)
        XCTAssertEqual(late?[day(22)], false)
        XCTAssertNil(late?[day(5)], "no usual yet in the first ten nights")
    }

    func testHardDaysStreaksAndRestDays() {
        var rows = (0..<70).map { row($0, strain: 8 + Double($0 % 5), exercise: $0 % 4 == 0 ? 0 : 1) }
        rows.append(row(70, strain: 19, exercise: 1))
        let made = input(rows, through: 70)
        XCTAssertEqual(made.features[HiddenPatternsPass.hardDay]?[day(70)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.hardDay]?[day(66)], false)
        XCTAssertEqual(made.features[HiddenPatternsPass.restDay]?[day(68)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.trainingStreak]?[day(67)], true, "65, 66, 67 all trained")
        XCTAssertEqual(made.features[HiddenPatternsPass.trainingStreak]?[day(69)], false, "68 was a rest day")
        XCTAssertNil(made.features[HiddenPatternsPass.hardDay]?[day(10)], "under twenty days of usual")
    }

    func testALoadSpikeIsAFactorAndACondition() {
        var rows = (0..<40).map { row($0, strain: 8) }
        for i in 40..<47 { rows.append(row(i, strain: 16)) }
        let made = input(rows, through: 46)
        XCTAssertEqual(made.features[HiddenPatternsPass.loadSpike]?[day(46)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.loadSpike]?[day(39)], false)
        XCTAssertTrue(made.conditions[HiddenPatternsPass.loadSpike]?.contains(day(46)) ?? false)
    }

    func testStepsAndShortNightsAgainstTheUsual() {
        var rows = (0..<30).map { row($0) }
        rows.append(row(30, sleep: 330, steps: 3_000))
        rows.append(row(31, sleep: 400, steps: 13_000))
        let made = input(rows, through: 31)
        XCTAssertEqual(made.features[HiddenPatternsPass.lowSteps]?[day(30)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.highSteps]?[day(31)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.shortNight]?[day(30)], true)
        XCTAssertEqual(made.features[HiddenPatternsPass.shortNight]?[day(31)], false, "20 minutes short is usual")
        XCTAssertEqual(made.conditions[HiddenPatternsPass.shortNight], [day(30)])
    }

    func testFridayAndSaturdayEveningsAreTheirOwnGroup() {
        let made = input((0..<7).map { row($0) }, through: 6)
        // 2026-01-01 is a Thursday: day 1 Friday, day 2 Saturday.
        XCTAssertEqual(made.group[day(0)], 0)
        XCTAssertEqual(made.group[day(1)], 1)
        XCTAssertEqual(made.group[day(2)], 1)
        XCTAssertEqual(made.group[day(3)], 0)
        XCTAssertEqual(made.conditions[HiddenPatternsPass.freeEvening], [day(1), day(2)])
    }

    func testJournalAnswersOutcomesAndContext() {
        let entries = [JournalEntry(day: day(1), question: "alcohol", answeredYes: true, notes: nil),
                       JournalEntry(day: day(2), question: "alcohol", answeredYes: false, notes: nil)]
        let made = input((0..<3).map { row($0) }, entries: entries, through: 2)
        XCTAssertEqual(made.features["alcohol"], [day(1): true, day(2): false])
        XCTAssertEqual(made.outcomes["sleep_minutes"]?[day(1)], 420)
        XCTAssertEqual(made.outcomes["deep_share"]?[day(1)] ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(made.context[day(1)]?.count, made.contextDimensions.count)
        XCTAssertEqual(made.context[day(1)]?.last ?? nil, 10, "the Effort of the day before")
        XCTAssertEqual(made.blocked, HiddenPatternsPass.blocked)
    }

    func testMedicationTheCycleAndFeelingsAreNeverSuggested() {
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("adhd_medication"))
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("pain_relief"))
        let feeling = JournalBehaviourCatalog.all.first { $0.isFeeling }!.id
        XCTAssertFalse(HiddenPatternsPass.isSuggestable(feeling + ".high"))
        if let cycle = JournalBehaviourCatalog.behaviours(in: .cycle).first {
            XCTAssertFalse(HiddenPatternsPass.isSuggestable(cycle.id))
        }
        XCTAssertTrue(HiddenPatternsPass.isSuggestable("alcohol"))
        XCTAssertTrue(HiddenPatternsPass.isSuggestable(HiddenPatternsPass.lateBedtime))
        XCTAssertTrue(HiddenPatternsPass.isSuggestable("Gassi mit dem Hund"), "an unsorted wording")
    }

    func testTheWearersOwnMedicationIsNeverSuggested() {
        // An own entry has an opaque id; its category and its own name decide (review B1).
        let own = ["custom.9af3": JournalBehaviourSetting(id: "custom.9af3", custom: true, nameOverride: "My tablets",
                                                           category: JournalBehaviourCategory.medication.rawValue, updatedTs: 0),
                   "custom.77": JournalBehaviourSetting(id: "custom.77", custom: true, nameOverride: "Elvanse",
                                                         category: JournalBehaviourCategory.supplements.rawValue, updatedTs: 0),
                   "custom.12": JournalBehaviourSetting(id: "custom.12", custom: true, nameOverride: "Evening walk",
                                                         category: JournalBehaviourCategory.movement.rawValue, updatedTs: 0),
                   "alcohol": JournalBehaviourSetting(id: "alcohol", category: JournalBehaviourCategory.medication.rawValue,
                                                      updatedTs: 0)]
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("custom.9af3", settings: own), "filed under Medication")
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("custom.77", settings: own), "its own name is a medicine")
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("alcohol", settings: own), "moved into Medication")
        XCTAssertTrue(HiddenPatternsPass.isSuggestable("custom.12", settings: own))
        XCTAssertFalse(PatternSuggestions.isSteerable("custom.9af3", settings: own))
        XCTAssertTrue(PatternSuggestions.isSteerable("custom.12", settings: own))
        XCTAssertFalse(HiddenPatternsPass.isSuggestable("custom.55",
                                                        settings: ["custom.55": .init(id: "custom.55", custom: true, updatedTs: 0)]),
                       "an own entry of no known kind")
    }

    func testSickAndTravelDaysLeaveTheSearch() {
        // Being ill brings rest days and low steps with it; those days are no evidence about either (review B6).
        let entries = [JournalEntry(day: day(30), question: "sick", answeredYes: true, notes: nil),
                       JournalEntry(day: day(40), question: "travel", answeredYes: true, notes: nil),
                       JournalEntry(day: day(30), question: "alcohol", answeredYes: true, notes: nil),
                       JournalEntry(day: day(32), question: "alcohol", answeredYes: true, notes: nil)]
        let made = input((0..<50).map { row($0) }, entries: entries, through: 49)
        XCTAssertNil(made.features["alcohol"]?[day(30)], "a sick day is no factor day")
        XCTAssertEqual(made.features["alcohol"]?[day(32)], true)
        XCTAssertNil(made.features[HiddenPatternsPass.restDay]?[day(31)], "nor the day after")
        XCTAssertNil(made.outcomes["recovery"]?[day(30)], "nor an outcome day")
        XCTAssertNil(made.outcomes["sleep_minutes"]?[day(40)])
        XCTAssertNotNil(made.outcomes["sleep_minutes"]?[day(41)], "travel leaves only its own day")
    }

    func testAnUnsortedWordingThatNamesAMedicineIsNeverSuggested() {
        for wording in ["Took ibuprofen", "Medikament genommen", "Schmerztablette", "pilule", "Melatonin vor dem Schlaf",
                        "приняла таблетку"] {
            XCTAssertFalse(HiddenPatternsPass.isSuggestable(wording), wording)
        }
        XCTAssertTrue(HiddenPatternsPass.isSuggestable("Spaziergang nach dem Essen"))
    }

    func testRowsLeaveOutWhatTheWhatWorksPageAlreadyShows() {
        func finding(_ feature: String, lag: Int = 1, condition: String? = nil) -> HiddenPatterns.Finding {
            HiddenPatterns.Finding(test: .init(feature: feature, outcome: "recovery", lag: lag, condition: condition,
                                               effect: -8, standardized: -0.5, pairs: 20, pValue: 0.001, reverse: nil),
                                   foundDay: "2026-06-01", forward: [-7, -9.25], state: .hypothesis)
        }
        let rows = HiddenPatternsPass.rows([finding("alcohol"), finding("alcohol", lag: 2),
                                            finding("alcohol", condition: "day.free_evening"),
                                            finding("adhd_medication")],
                                           known: ["alcohol|recovery"], computedDay: "2026-12-12")
        XCTAssertEqual(rows.map(\.id).sorted(), ["adhd_medication|recovery|1|", "alcohol|recovery|1|day.free_evening",
                                                 "alcohol|recovery|2|"])
        let medication = rows.first { $0.feature == "adhd_medication" }
        XCTAssertEqual(medication?.suggestable, false)
        XCTAssertEqual(medication?.forward, "[-7.000,-9.250]")
        XCTAssertEqual(medication?.state, "hypothesis")
    }

    func testRunsOnceAWeekUnlessForced() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "A", registeredWhoopIds: ["A"])
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let first = await HiddenPatternsPass.run(reader: reader, now: now)
        XCTAssertTrue(first)
        let again = await HiddenPatternsPass.run(reader: reader, now: now.addingTimeInterval(3 * 86_400))
        XCTAssertFalse(again, "within the week")
        let forced = await HiddenPatternsPass.run(reader: reader, now: now.addingTimeInterval(3 * 86_400), force: true)
        XCTAssertTrue(forced)
        let weekLater = await HiddenPatternsPass.run(reader: reader, now: now.addingTimeInterval(10 * 86_400))
        XCTAssertTrue(weekLater)
        let stored = try await store.hiddenPatterns()
        XCTAssertTrue(stored.isEmpty, "an empty history finds nothing")
    }
}
