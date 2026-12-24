import XCTest
@testable import StrandCore
import StrandAnalytics
import WhoopStore

final class JournalSuggestionsTests: XCTestCase {

    func testTheEvidenceOrderNamesOnlyAskableEntriesOutsideTheSensitiveAreas() {
        XCTAssertEqual(Set(JournalSuggestions.evidenceOrder).count, JournalSuggestions.evidenceOrder.count)
        for id in JournalSuggestions.evidenceOrder {
            let def = JournalBehaviourCatalog.behaviour(id)
            XCTAssertNotNil(def, id)
            XCTAssertNotEqual(def?.kind, .derived, id)
            XCTAssertFalse(JournalSuggestions.onlyWhenMentioned.contains(def!.category), id)
        }
    }

    func testCandidatesLeaveOutWhatIsAskedDecidedDerivedAndSensitiveUnlessMentioned() {
        let settings = [JournalBehaviourSetting(id: "sauna", active: false, updatedTs: 1)]
        var c = Set(JournalSuggestions.candidates(settings: settings, asked: ["alcohol"]))
        XCTAssertFalse(c.contains("alcohol"), "already asked")
        XCTAssertFalse(c.contains("sauna"), "declined once stays declined")
        XCTAssertFalse(c.contains("caffeine_late"), "derived")
        XCTAssertFalse(c.contains("mood"), "day check")
        XCTAssertFalse(c.contains("sleep_medication"), "medication only when mentioned")
        XCTAssertFalse(c.contains("period"), "cycle only when mentioned")
        XCTAssertFalse(c.contains("cannabis"))
        XCTAssertTrue(c.contains("bedroom_warm"))
        c = Set(JournalSuggestions.candidates(settings: settings, asked: ["alcohol"], mentioned: ["sleep_medication"]))
        XCTAssertTrue(c.contains("sleep_medication"))
        XCTAssertFalse(c.contains("period"))
    }

    func testMentionsAreFoundByNameInAnyLanguage() {
        let de = JournalBehaviourNames.name("sleep_medication", languageTag: "de")!
        let found = JournalSuggestions.mentioned(in: ["Seit Montag nehme ich \(de) abends", "nothing here"])
        XCTAssertTrue(found.contains("sleep_medication"))
        XCTAssertTrue(JournalSuggestions.mentioned(in: ["How about a sauna later?"]).contains("sauna"))
        XCTAssertFalse(JournalSuggestions.mentioned(in: ["saunarium"]).contains("sauna"), "a whole name, not a part")
    }

    func testUnexplainedMorningsSkipWhatAHarmfulEntryOrSicknessExplains() {
        var outcome: [String: Double] = [:]
        for i in 0..<20 { outcome[WeeklyDigestEngine.addDays("2026-11-10", i)] = Double(60 + i % 5) }
        // Five weak mornings.
        let weak = ["2026-11-12", "2026-11-15", "2026-11-18", "2026-11-21", "2026-11-24"]
        for day in weak { outcome[day] = 20 }
        let observations = [
            JournalObservation(day: "2026-11-11", behaviourId: "alcohol", answer: true, provenance: .wearer),
            JournalObservation(day: "2026-11-15", behaviourId: "sick", answer: true, provenance: .wearer),
            JournalObservation(day: "2026-11-17", behaviourId: "sauna", answer: true, provenance: .wearer),
        ]
        let effects = [
            BehaviourEffectRow(behaviourId: "alcohol", outcome: "recovery", kind: "occurrence", window: "all", lag: 1,
                               nWith: 10, nWithout: 10, delta: -8, stage: "clear", shown: true, computedDay: "2026-11-30"),
            BehaviourEffectRow(behaviourId: "sauna", outcome: "recovery", kind: "occurrence", window: "all", lag: 1,
                               nWith: 10, nWithout: 10, delta: 4, stage: "clear", shown: true, computedDay: "2026-11-30"),
        ]
        let open = JournalSuggestions.unexplainedMornings(outcome: outcome, observations: observations, effects: effects,
                                                          from: "2026-11-10", to: "2026-11-29")
        XCTAssertEqual(open, ["2026-11-18", "2026-11-21", "2026-11-24"],
                       "alcohol the evening before explains 11-12, sickness 11-15, a helpful sauna explains nothing")
        XCTAssertTrue(JournalSuggestions.unexplainedMornings(outcome: ["2026-11-10": 20], observations: [], effects: [],
                                                             from: "2026-11-10", to: "2026-11-29").isEmpty)
    }

    func testComputedSuggestionsNeedUnexplainedMorningsAndSwapAboveFifteenQuestions() {
        let candidates = ["glycine", "bedroom_warm", "sleep_medication", "noisy_night", "sauna"]
        XCTAssertTrue(JournalSuggestions.computed(candidates: candidates, unexplained: 3, dailyQuestionCount: 8,
                                                  leastDifference: []).isEmpty)
        let two = JournalSuggestions.computed(candidates: candidates, unexplained: 6, dailyQuestionCount: 8,
                                              leastDifference: ["single"])
        XCTAssertEqual(two.map(\.behaviourId), ["bedroom_warm", "noisy_night"])
        XCTAssertEqual(two.compactMap(\.swapFor), [])
        let swaps = JournalSuggestions.computed(candidates: candidates, unexplained: 6, dailyQuestionCount: 18,
                                                leastDifference: ["mood", "single", "keto"])
        XCTAssertEqual(swaps.map(\.swapFor), ["single", "keto"], "never swaps out the day check")
    }

    func testTheCoachReplyIsCheckedAgainstTheCandidates() {
        let context = JournalSuggestions.Context(candidates: ["bedroom_warm", "glycine", "noisy_night"],
                                                 unexplained: ["2026-12-01"], dailyQuestionCount: 18,
                                                 asked: ["single", "keto", "alcohol"],
                                                 leastDifference: ["single", "keto", "alcohol"])
        let reply = """
        ADD made_up | invented
        SWAP glycine alcohol | You said you sleep badly after late training.
        ADD bedroom_warm | Your weak mornings follow warm nights.
        ADD noisy_night | a third one
        """
        let out = JournalSuggestions.parse(reply, context: context)
        XCTAssertEqual(out.map(\.behaviourId), ["glycine", "bedroom_warm"])
        XCTAssertEqual(out.map(\.swapFor), ["alcohol", "single"], "an ADD above fifteen questions still swaps")
        XCTAssertEqual(out.first?.reason, "You said you sleep badly after late training.")
        XCTAssertTrue(out.allSatisfy(\.byCoach))

        var few = context
        few.dailyQuestionCount = 8
        XCTAssertEqual(JournalSuggestions.parse("SWAP glycine alcohol | why", context: few).first?.swapFor, nil)
        XCTAssertTrue(JournalSuggestions.parse("", context: few).isEmpty)
        var withSources = context
        withSources.workouts = ["Strength training: 8 of 30 days"]
        let prompt = JournalSuggestions.prompt(context: withSources, goals: ["Sleep 8 hours"], chatMentions: [],
                                               languageTag: "de")
        XCTAssertTrue(prompt.contains("Swaps needed: yes"))
        XCTAssertTrue(prompt.contains("glycine | "))
        XCTAssertTrue(prompt.contains("- Strength training: 8 of 30 days"))
        let summary = JournalSuggestions.sourceSummary([
            JournalObservation(day: "2026-12-01", behaviourId: "late_meal", answer: true, sources: ["food-log"], provenance: .measured),
            JournalObservation(day: "2026-12-02", behaviourId: "late_meal", answer: true, sources: ["food-log"], provenance: .measured),
            JournalObservation(day: "2026-12-02", behaviourId: "sauna", answer: true, sources: ["workouts"], provenance: .measured),
            JournalObservation(day: "2026-12-03", behaviourId: "sauna", answer: false, sources: ["workouts"], provenance: .measured),
        ], days: 30)
        XCTAssertEqual(summary.foodLog.count, 1)
        XCTAssertTrue(summary.foodLog[0].hasSuffix(": 2 of 30 days"))
        XCTAssertEqual(summary.workouts, ["Sauna: 1 of 30 days"])
    }

    func testTheWeeklyGateAndAcceptingOrDeclining() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(JournalSuggestions.due(lastTs: nil, now: now))
        XCTAssertFalse(JournalSuggestions.due(lastTs: 1_800_000_000 - 6 * 86_400, now: now))
        XCTAssertTrue(JournalSuggestions.due(lastTs: 1_800_000_000 - 7 * 86_400, now: now))

        let store = try await WhoopStore.inMemory()
        try await JournalSuggestions.markSet(store: store, now: now)
        let last = await JournalSuggestions.lastSetTs(store: store)
        XCTAssertEqual(last, 1_800_000_000)
        try await JournalSuggestions.accept(store: store, .init(behaviourId: "glycine", swapFor: "keto", byCoach: false))
        try await JournalSuggestions.decline(store: store, behaviourId: "noisy_night")
        let settings = Dictionary(uniqueKeysWithValues: try await store.journalBehaviourSettings().map { ($0.id, $0) })
        XCTAssertEqual(settings["glycine"]?.active, true)
        XCTAssertEqual(settings["keto"]?.active, false)
        XCTAssertEqual(settings["noisy_night"]?.active, false)
        XCTAssertFalse(JournalSuggestions.candidates(settings: Array(settings.values), asked: []).contains("noisy_night"))
    }
}
