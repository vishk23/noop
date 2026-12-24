import XCTest
import StrandTraining
import WhoopStore
@testable import StrandCore

final class CoachDataInventoryTests: XCTestCase {

    // MARK: - Coverage

    func testCoverageCountsEntriesAndDistinctDaysAndSkipsMalformedKeys() {
        let coverage = CoachDataInventory.Coverage.of(dayKeys: [
            "2026-12-01", "2026-11-03", "2026-12-01", "garbage", "2026-1-5", "2026-11-20",
        ])
        XCTAssertEqual(coverage, .init(firstDay: "2026-11-03", lastDay: "2026-12-01", days: 3, entries: 4))
        XCTAssertNil(CoachDataInventory.Coverage.of(dayKeys: [String]()))
        XCTAssertNil(CoachDataInventory.Coverage.of(dayKeys: ["not a day"]))
    }

    func testMergingKeepsTheOuterSpanSumsEntriesAndDropsAnUnknowableDayCount() {
        let a = CoachDataInventory.Coverage(firstDay: "2020-01-01", lastDay: "2024-05-01", days: 900, entries: 900)
        let b = CoachDataInventory.Coverage(firstDay: "2022-03-01", lastDay: "2026-12-07", days: 400, entries: 1_200)
        XCTAssertEqual(CoachDataInventory.Coverage.merging([a, b]),
                       .init(firstDay: "2020-01-01", lastDay: "2026-12-07", days: nil, entries: 2_100))
        XCTAssertEqual(CoachDataInventory.Coverage.merging([a]), a)
        XCTAssertNil(CoachDataInventory.Coverage.merging([]))
    }

    // MARK: - Lines

    func testAreaLineSaysCountsSpanFreshnessSourcesAndTools() {
        let area = CoachDataInventory.Area(
            name: "Workouts", noun: ("session", "sessions"),
            coverage: .init(firstDay: "2025-01-10", lastDay: "2026-12-06", days: 190, entries: 210),
            sources: ["Apple Health", "WHOOP / NOOP"], readWith: ["get_recent_workouts"])
        XCTAssertEqual(CoachDataInventory.areaLine(area, today: "2026-12-08"),
                       "Workouts: 210 sessions on 190 days, 2025-01-10 to 2026-12-06 (latest 2 days ago); "
                       + "sources: Apple Health, WHOOP / NOOP; read with get_recent_workouts")
    }

    func testAreaLineFreshnessWordsAndSingulars() {
        let today = CoachDataInventory.Area(name: "Sleep", noun: ("night", "nights"),
                                            coverage: .init(firstDay: "2026-12-08", lastDay: "2026-12-08", days: 1, entries: 1))
        XCTAssertEqual(CoachDataInventory.areaLine(today, today: "2026-12-08"), "Sleep: 1 night, on 2026-12-08 (latest today)")
        let yesterday = CoachDataInventory.Area(name: "Sleep", noun: ("night", "nights"),
                                                coverage: .init(firstDay: "2026-12-01", lastDay: "2026-12-07", days: 7, entries: 7))
        XCTAssertTrue(CoachDataInventory.areaLine(yesterday, today: "2026-12-08").hasSuffix("(latest yesterday)"))
        let merged = CoachDataInventory.Area(name: "Apple Health", noun: ("reading", "readings"),
                                             coverage: .init(firstDay: "2019-03-01", lastDay: "2026-12-07", days: nil, entries: 48_210),
                                             detail: "12 kinds of measurement")
        XCTAssertEqual(CoachDataInventory.areaLine(merged, today: "2026-12-08"),
                       "Apple Health: 48210 readings, 2019-03-01 to 2026-12-07 (latest yesterday); 12 kinds of measurement")
    }

    func testAnEmptyAreaSaysNothingIsStoredAndANoteOnlyAreaDoesNot() {
        let empty = CoachDataInventory.Area(name: "Food log", coverage: nil, readWith: ["get_food_log"])
        XCTAssertEqual(CoachDataInventory.areaLine(empty, today: "2026-12-08"),
                       "Food log: nothing stored yet; read with get_food_log")
        let noted = CoachDataInventory.Area(name: "Stress", coverage: nil, detail: "today's reading only")
        XCTAssertEqual(CoachDataInventory.areaLine(noted, today: "2026-12-08"), "Stress: today's reading only")
    }

    // MARK: - Report

    func testReportCarriesEverySectionAndTheAnsweringRule() {
        let report = CoachDataInventory.report(
            today: "2026-12-08",
            areas: [.init(name: "Sleep", noun: ("night", "nights"),
                          coverage: .init(firstDay: "2026-01-01", lastDay: "2026-12-08", days: 300, entries: 300),
                          readWith: ["get_sleep_detail"])],
            memory: .init(items: [.init(category: "Goal", text: "Wants to run a half marathon in spring.",
                                        pinned: false, status: .confirmed, savedDay: "2026-11-02")],
                          expired: 2, conversations: 31),
            withheld: ["Today's stress level", "Sensitive journal entries"],
            storedOnly: [.init(name: "ECG recordings", coverage: .init(firstDay: "2026-10-08", lastDay: "2026-11-02",
                                                                       days: 3, entries: 4), noun: "recordings"),
                         .init(name: "Workout routes", coverage: nil)])
        XCTAssertTrue(report.hasPrefix("WHAT I KNOW ABOUT THE USER (local inventory on 2026-12-08"))
        XCTAssertTrue(report.contains("  • Sleep: 300 nights, 2026-01-01 to 2026-12-08 (latest today); read with get_sleep_detail"))
        XCTAssertTrue(report.contains("MY SAVED MEMORY ABOUT THE USER (1 fact in force):"))
        XCTAssertTrue(report.contains("  • [Goal, saved 2026-11-02] Wants to run a half marathon in spring."))
        XCTAssertTrue(report.contains("2 expired facts are kept but no longer used; 31 past conversations are stored"))
        XCTAssertTrue(report.contains("NOT SHARED WITH ME"))
        XCTAssertTrue(report.contains("  • Today's stress level\n  • Sensitive journal entries"))
        XCTAssertTrue(report.contains("  • ECG recordings: 4 recordings on 3 days, 2026-10-08 to 2026-11-02 (latest 36 days ago)"))
        XCTAssertFalse(report.contains("Workout routes"), "stored-only data with nothing kept is not listed")
        XCTAssertTrue(report.contains("Never claim data that is not listed here."))
    }

    func testWithoutTheMemoryGrantNoFactTextAppears() {
        let report = CoachDataInventory.report(today: "2026-12-08", areas: [], memory: nil,
                                               withheld: ["Facts you asked it to remember"], storedOnly: [])
        XCTAssertFalse(report.contains("MY SAVED MEMORY"))
        XCTAssertTrue(report.contains("  • Nothing: no kind of health data is shared with me right now."))
        XCTAssertTrue(report.contains("  • Facts you asked it to remember"))
    }

    func testMemoryListsPinnedFirstThenNewestMarksStatusAndCaps() {
        var items: [CoachDataInventory.MemoryItem] = [
            .init(category: "Preference", text: "Prefers morning runs.", pinned: false, status: .confirmed, savedDay: "2026-10-01"),
            .init(category: "Injury", text: "Left knee hurts on stairs.", pinned: true, status: .confirmed, savedDay: "2026-09-01"),
            .init(category: "Physiology", text: "HRV drops after late meals.", pinned: false, status: .hypothesis, savedDay: "2026-11-01"),
            .init(category: "Schedule", text: "Works night shifts on Fridays.", pinned: false, status: .unconfirmed, savedDay: "2026-11-01"),
        ]
        let lines = CoachDataInventory.memoryLines(.init(items: items, expired: 0, conversations: 1))
        XCTAssertEqual(Array(lines.dropFirst().prefix(4)), [
            "  • [Injury, pinned, saved 2026-09-01] Left knee hurts on stairs.",
            "  • [Physiology, hypothesis, saved 2026-11-01] HRV drops after late meals.",
            "  • [Schedule, unconfirmed, ask before relying on it, saved 2026-11-01] Works night shifts on Fridays.",
            "  • [Preference, saved 2026-10-01] Prefers morning runs.",
        ])
        XCTAssertEqual(lines.last, "  1 past conversation is stored (search_past_conversations reads them).")

        items = (0..<(CoachDataInventory.memoryLimit + 5)).map {
            .init(category: "Other", text: "Fact \($0).", pinned: false, status: .confirmed, savedDay: "2026-11-01")
        }
        let capped = CoachDataInventory.memoryLines(.init(items: items, expired: 0, conversations: 0))
        XCTAssertEqual(capped.filter { $0.hasPrefix("  • [Other") }.count, CoachDataInventory.memoryLimit)
        XCTAssertTrue(capped.contains("  • 5 more facts are saved; ask about a topic to bring the matching ones up."))
    }

    func testAFactIsQuotedOnOneLineAndCutAtAWord() {
        XCTAssertEqual(CoachDataInventory.oneLine("  two\nlines  "), "two lines")
        let long = Array(repeating: "word", count: 80).joined(separator: " ")
        let cut = CoachDataInventory.oneLine(long)
        XCTAssertTrue(cut.hasSuffix(" …"))
        XCTAssertLessThanOrEqual(cut.count, CoachDataInventory.factCharacterLimit + 2)
        XCTAssertFalse(cut.dropLast(2).hasSuffix("wor"))
    }

    func testDayArithmetic() {
        XCTAssertEqual(CoachDataInventory.daysBetween("2026-11-30", "2026-12-08"), 8)
        XCTAssertEqual(CoachDataInventory.daysBetween("2024-02-28", "2024-03-01"), 2)
        XCTAssertNil(CoachDataInventory.daysBetween("2026-13", "2026-12-08"))
        XCTAssertEqual(CoachDataInventory.dayKey(0, timeZone: TimeZone(identifier: "UTC")!), "1970-01-01")
    }

    // MARK: - The question

    func testRecognisesInventoryQuestionsInEnglishAndGerman() {
        for question in [
            "What do you know about me?", "Which data do you have?", "what data do you have access to",
            "What have you saved about me so far?", "What can you see about me?",
            "Was weißt du über mich?", "Was weisst du alles über mich", "Welche Daten hast du von mir?",
            "Worauf hast du Zugriff?", "Was hast du dir über mich gemerkt?", "Was weisst du ueber mich?",
            "Was hast du fuer Daten?",
        ] {
            XCTAssertTrue(CoachDataInventory.asksWhatCoachKnows(question), question)
        }
    }

    func testOrdinaryCoachingQuestionsDoNotOpenTheInventory() {
        for question in [
            "Should I run today?", "What do you know about HRV?", "How did I sleep?",
            "Was weißt du über Zone 2 Training?", "Know any good stretches for my back?",
        ] {
            XCTAssertFalse(CoachDataInventory.asksWhatCoachKnows(question), question)
        }
    }

    func testAPhraseMatchesWholeWordsOnlyNotTheStartOfALongerWord() {
        // "about me" is the start of "about melatonin", "on me" of "on metformin": a substring match opened the
        // inventory (and the saved memory) for an ordinary knowledge question.
        for question in [
            "What do you know about melatonin?", "What do you know about meditation?",
            "what do you know about meal timing", "What do you have on metformin?",
            "Was weißt du über Mikronährstoffe?", "Was weißt du von Mirtazapin?",
            "Welche Daten hast dunkel markiert?",
        ] {
            XCTAssertFalse(CoachDataInventory.asksWhatCoachKnows(question), question)
        }
        for question in ["What do you have on me?", "what do you know about me", "Was weißt du von mir"] {
            XCTAssertTrue(CoachDataInventory.asksWhatCoachKnows(question), question)
        }
    }

    // MARK: - Self reports

    func testSessionRatingMatchesExactThenNearestWithinTolerance() {
        let ratings: [CoachSelfReports.SessionRating] = [
            .init(startTs: 1_000, rpe: 6, ratedAtTs: 5_000),
            .init(startTs: 1_000, rpe: 7, ratedAtTs: 6_000),
            .init(startTs: 10_120, rpe: 8, ratedAtTs: nil),
            .init(startTs: 20_000, rpe: 4, ratedAtTs: nil),
        ]
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 1_000, in: ratings)?.rpe, 7, "the later answer wins a tie")
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 10_000, in: ratings)?.rpe, 8)
        XCTAssertNil(CoachSelfReports.rating(forWorkoutStart: 20_000 + CoachSelfReports.ratingMatchToleranceS + 1, in: ratings))
        XCTAssertEqual(CoachSelfReports.ratingPhrase(.init(startTs: 0, rpe: 7, ratedAtTs: nil)), "the user rated it 7/10")
        XCTAssertEqual(CoachSelfReports.ratingPhrase(.init(startTs: 0, rpe: 6.5, ratedAtTs: nil)), "the user rated it 6.5/10")
    }

    func testARatingGoesToItsNearestWorkoutOnly() {
        // Two sessions 120 s apart (a merge of two sources, or a warm-up logged on its own): the rating stored
        // against the second one must not be quoted on the first as well.
        let ratings: [CoachSelfReports.SessionRating] = [.init(startTs: 10_120, rpe: 8, ratedAtTs: nil)]
        let starts = [10_000, 10_120]
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 10_120, in: ratings, workoutStarts: starts)?.rpe, 8)
        XCTAssertNil(CoachSelfReports.rating(forWorkoutStart: 10_000, in: ratings, workoutStarts: starts))
        // A rating exactly between two sessions goes to the earlier one, never to both.
        let between: [CoachSelfReports.SessionRating] = [.init(startTs: 10_060, rpe: 5, ratedAtTs: nil)]
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 10_000, in: between, workoutStarts: starts)?.rpe, 5)
        XCTAssertNil(CoachSelfReports.rating(forWorkoutStart: 10_120, in: between, workoutStarts: starts))
        // Each of two close sessions keeps its own rating.
        let both: [CoachSelfReports.SessionRating] = [.init(startTs: 10_000, rpe: 3, ratedAtTs: nil),
                                                      .init(startTs: 10_120, rpe: 9, ratedAtTs: nil)]
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 10_000, in: both, workoutStarts: starts)?.rpe, 3)
        XCTAssertEqual(CoachSelfReports.rating(forWorkoutStart: 10_120, in: both, workoutStarts: starts)?.rpe, 9)
    }

    func testMuscleFeelAgeCountsLocalCalendarDaysNotWholeDayBlocks() {
        let utc = TimeZone(identifier: "UTC")!
        // 08:00 today; the answer came at 23:00 last night: nine hours ago, but yesterday.
        let now = 100 * 86_400 + 8 * 3_600
        let lastNight = MuscleRecoveryFeedback(muscleGroup: .chest, ts: 100 * 86_400 - 3_600, feeling: 1)
        XCTAssertEqual(CoachSelfReports.muscleFeelLines([lastNight], now: now, timeZone: utc),
                       ["chest: slightly tired (1 day ago)"])
        // 01:00 today; the answer came at 23:00 the day before yesterday: 26 hours, but two calendar days.
        let early = 100 * 86_400 + 3_600
        let twoNightsAgo = MuscleRecoveryFeedback(muscleGroup: .chest, ts: 99 * 86_400 - 3_600, feeling: 1)
        XCTAssertEqual(CoachSelfReports.muscleFeelLines([twoNightsAgo], now: early, timeZone: utc),
                       ["chest: slightly tired (2 days ago)"])
    }

    func testMuscleFeelKeepsTheLatestAnswerPerMuscleInTheWindow() {
        let now = 100 * 86_400 + 12 * 3_600
        let answers = [
            MuscleRecoveryFeedback(muscleGroup: .chest, ts: now - 5 * 86_400, feeling: 3),
            MuscleRecoveryFeedback(muscleGroup: .chest, ts: now - 2 * 86_400, feeling: 2),
            MuscleRecoveryFeedback(muscleGroup: .upperBack, ts: now - 3_600, feeling: 0),
            MuscleRecoveryFeedback(muscleGroup: .quadriceps, ts: now - 20 * 86_400, feeling: 3),
            MuscleRecoveryFeedback(muscleGroup: .other, ts: now - 3_600, feeling: 1),
            MuscleRecoveryFeedback(muscleGroup: .calves, ts: now - 86_400, feeling: 9),
        ]
        XCTAssertEqual(CoachSelfReports.muscleFeelLines(answers, now: now, timeZone: TimeZone(identifier: "UTC")!),
                       ["upper back: fresh (today)", "chest: clearly tired (2 days ago)"])
        XCTAssertNil(CoachSelfReports.muscleFeelBlock([], now: now))
        XCTAssertTrue(CoachSelfReports.muscleFeelBlock(answers, now: now)?
            .hasPrefix("HOW THE USER SAID THEIR MUSCLES FEEL") ?? false)
    }

    func testJointPainLinesKeepTheTwoWeekWindowAndNameTheExercise() {
        let reports = [
            ExerciseSwap.PainReport(exerciseId: "bench_press", day: "2026-11-30"),
            ExerciseSwap.PainReport(exerciseId: "bench_press", day: "2026-12-06"),
            ExerciseSwap.PainReport(exerciseId: "back_squat", day: "2026-12-07"),
            ExerciseSwap.PainReport(exerciseId: "deadlift", day: "2026-11-01"),
        ]
        XCTAssertEqual(CoachSelfReports.jointPainLines(reports, titles: ["bench_press": "Bench Press"], today: "2026-12-08"), [
            "back squat: 1 report, latest 2026-12-07",
            "Bench Press: 2 reports, latest 2026-12-06, more than once within two weeks",
        ])
        XCTAssertNil(CoachSelfReports.jointPainBlock([], titles: [:], today: "2026-12-08"))
        // The reports the coach can read are the ones the block shows: one window, named once.
        XCTAssertEqual(CoachSelfReports.jointPainReportsInWindow(reports, today: "2026-12-08").map(\.day),
                       ["2026-11-30", "2026-12-06", "2026-12-07"])
        XCTAssertEqual(CoachSelfReports.jointPainWindowDays, ExerciseSwap.holdDays)
        XCTAssertTrue(CoachSelfReports.jointPainBlock(reports, titles: [:], today: "2026-12-08")?
            .contains("do not diagnose") ?? false)
    }
}
