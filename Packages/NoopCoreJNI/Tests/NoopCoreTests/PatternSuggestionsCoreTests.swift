import XCTest
import StrandAnalytics
import StrandCore
@testable import WhoopStore
@testable import NoopCore

/// Suggestions and experiments as both phones show them (memory coach plan, package 8): the proposal in words for every
/// steerable factor, the card's items and their answers by state, the result words for every verdict, the two letters
/// with ids that do not repeat, the remembered reason, the habit a kept experiment becomes, and the core ops.
final class PatternSuggestionsCoreTests: XCTestCase {
    private func row(_ feature: String, intended: Bool = false, state: PatternSuggestions.State = .offered,
                     verdict: PatternExperiment.Verdict? = nil) -> PatternExperimentRow {
        PatternExperimentRow(id: "\(feature)|recovery|1|", feature: feature, outcome: "recovery", lag: 1, condition: nil,
                             intended: intended, state: state.rawValue, offeredDay: "2026-12-01",
                             startDay: state == .offered ? nil : "2026-12-02", endDay: state == .offered ? nil : "2026-12-15",
                             verdict: verdict?.rawValue, difference: verdict == nil ? nil : 6.4,
                             keptDays: verdict == nil ? nil : 11, knownDays: verdict == nil ? nil : 13)
    }

    private func pattern(_ feature: String) -> HiddenPatternRow {
        HiddenPatternRow(id: "\(feature)|recovery|1|", feature: feature, outcome: "recovery", lag: 1, condition: nil,
                         effect: -8, standardized: -0.6, pairs: 30, p: 0.001, foundDay: "2026-10-01",
                         forward: "[-7,-9,-8,-6,-10]", state: "confirmed", suggestable: true, computedDay: "2026-12-01")
    }

    private let named: (String) -> String = { $0 == "alcohol" ? "Alcohol" : $0 }

    func testEverySteerableFactorHasAProposalInBothDirections() {
        let derived = [HiddenPatternsPass.lateBedtime, HiddenPatternsPass.earlyBedtime, HiddenPatternsPass.restDay,
                       HiddenPatternsPass.hardDay, HiddenPatternsPass.trainingStreak, HiddenPatternsPass.loadSpike,
                       HiddenPatternsPass.lowSteps, HiddenPatternsPass.highSteps]
        for feature in derived {
            for intended in [true, false] {
                let text = PatternSuggestionsText.proposal(row(feature, intended: intended), name: named)
                XCTAssertTrue(text.hasPrefix("For two weeks, "), "\(feature) \(intended): \(text)")
                XCTAssertFalse(text.contains("day."), "no raw key in \(text)")
            }
        }
        XCTAssertEqual(PatternSuggestionsText.proposal(row("alcohol"), name: named),
                       "For two weeks, leave out \u{201C}Alcohol\u{201D}.")
        XCTAssertEqual(PatternSuggestionsText.proposal(row("magnesium", intended: true), name: named),
                       "For two weeks, do \u{201C}magnesium\u{201D} more often.")
    }

    func testEachStateOffersOnlyTheAnswersThatApply() {
        let cases: [(PatternSuggestions.State, [String])] = [
            (.offered, ["try", "notNow", "notForMe"]), (.notNow, ["try", "notForMe"]), (.notForMe, []),
            (.running, ["stop"]), (.finished, ["keep", "drop"]), (.kept, []), (.dropped, []),
        ]
        for (state, actions) in cases {
            let item = PatternSuggestionsText.item(row("alcohol", state: state, verdict: state == .finished ? .helped : nil),
                                                   pattern: pattern("alcohol"), progress: nil, name: named)
            XCTAssertEqual(item.actions, actions, "\(state)")
            XCTAssertFalse(item.label.isEmpty)
            for action in actions { XCTAssertNotNil(PatternSuggestions.Action(rawValue: action)) }
        }
        let running = PatternSuggestionsText.item(row("alcohol", state: .running), pattern: nil,
                                                  progress: (day: 4, kept: 3, known: 4), name: named)
        XCTAssertEqual(running.label, "Experiment, day 4 of 14")
        XCTAssertEqual(running.progress, "Kept to it so far: 3 of 4")
        XCTAssertEqual(running.finding, "your Charge", "without its pattern the outcome still names it")
    }

    func testEveryVerdictHasItsWords() {
        let helped = PatternSuggestionsText.resultText(row("alcohol", state: .finished, verdict: .helped))
        XCTAssertEqual(helped, "It helped: your Charge was better by about 6 points than on similar days before. Days you kept to it: 11 of 13.")
        XCTAssertTrue(PatternSuggestionsText.resultText(row("alcohol", state: .finished, verdict: .worse))
            .hasPrefix("Rather worse:"))
        XCTAssertTrue(PatternSuggestionsText.resultText(row("alcohol", state: .finished, verdict: .noDifference))
            .hasPrefix("No clear difference"))
        XCTAssertTrue(PatternSuggestionsText.resultText(row("alcohol", state: .finished, verdict: .tooFewDays))
            .hasPrefix("Too few days to tell"))
    }

    func testLettersComeForAnOfferAndAResultOnly() {
        let rows = [row("alcohol"), row("a", state: .running), row("b", state: .finished, verdict: .helped),
                    row("c", state: .kept, verdict: .helped), row("d", state: .notForMe)]
        let letters = PatternSuggestionsText.letters(rows, patterns: [pattern("alcohol")], name: named)
        XCTAssertEqual(letters.map(\.kind), ["coach-suggestion", "experiment-result"])
        XCTAssertEqual(letters.map(\.id), ["suggestion:alcohol|recovery|1|:2026-12-01",
                                           "experiment:b|recovery|1|:2026-12-15"])
        XCTAssertTrue(letters[0].body.contains("For two weeks, leave out"))
        XCTAssertTrue(letters[0].body.contains("memory page"))
        XCTAssertTrue(letters[1].body.contains("It helped"))
        for kind in [AppMessageKind.coachSuggestion, .experimentResult] {
            XCTAssertTrue(kind.isLetter)
            XCTAssertEqual(kind.priority, .info, "never a notification")
            XCTAssertEqual(kind.topic, "coach")
        }
    }

    func testTheReasonIsRememberedAndAKeptJournalFactorBecomesAHabit() {
        XCTAssertEqual(PatternSuggestionsText.memoryFact(row("alcohol"), reason: "Only at weddings", name: named),
                       "A suggestion of leaving out Alcohol does not suit me: Only at weddings")
        let habit = PatternSuggestionsText.habitGoal(row("alcohol"))
        XCTAssertEqual(habit?.key, "alcohol")
        XCTAssertEqual(habit?.wantsYes, false)
        XCTAssertEqual(habit?.target, 5)
        XCTAssertNil(PatternSuggestionsText.habitGoal(row(HiddenPatternsPass.lateBedtime)), "no journal goal counts it")
    }

    func testTheOpsServeTheCardTakeAnswersAndListLetters() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "dev", registeredWhoopIds: ["dev"])
        try await store.replaceHiddenPatterns([pattern(HiddenPatternsPass.lateBedtime)])
        try await store.upsertPatternExperiment(row(HiddenPatternsPass.lateBedtime))
        let id = row(HiddenPatternsPass.lateBedtime).id

        let card = await CoreHiddenPatterns.suggestions("coach.suggestions", args: ["lang": "en"], store: store,
                                                        reader: reader)
        XCTAssertTrue(card?.contains("\"title\":\"Suggestions and experiments\"") == true, card ?? "")
        XCTAssertTrue(card?.contains("\"actions\":[\"try\",\"notNow\",\"notForMe\"]") == true, card ?? "")
        let letters = await CoreHiddenPatterns.suggestions("coach.suggestions.letters", args: [:], store: store,
                                                           reader: reader)
        XCTAssertTrue(letters?.contains("coach-suggestion") == true, letters ?? "")

        let tried = await CoreHiddenPatterns.suggestions("coach.suggestions.answer", args: ["id": id, "action": "try"],
                                                         store: store, reader: reader)
        XCTAssertTrue(tried?.contains("\"ok\":\"true\"") == true, tried ?? "")
        let state = try await store.patternExperiments().first?.state
        XCTAssertEqual(state, "running")
        let wrong = await CoreHiddenPatterns.suggestions("coach.suggestions.answer", args: ["id": id, "action": "keep"],
                                                         store: store, reader: reader)
        XCTAssertEqual(wrong, #"{"ok":false}"#)
        let bad = await CoreHiddenPatterns.suggestions("coach.suggestions.answer", args: ["id": id], store: store,
                                                       reader: reader)
        XCTAssertEqual(bad, #"{"ok":false}"#)
        let other = await CoreHiddenPatterns.suggestions("coach.suggestionsX", args: [:], store: store, reader: reader)
        XCTAssertNil(other)
        let after = await CoreHiddenPatterns.suggestions("coach.suggestions.letters", args: [:], store: store,
                                                         reader: reader)
        XCTAssertEqual(after, #"{"letters":[]}"#, "a running experiment writes no letter")
    }

    func testARunningExperimentIsAMomentumRowWithItsDay() async throws {
        let store = try await WhoopStore.inMemory()
        var running = row("alcohol", state: .running)
        running.startDay = "2026-12-10"
        running.endDay = "2026-12-23"
        try await store.upsertPatternExperiment(running)
        try await store.upsertPatternExperiment(row("other", state: .offered))
        let rows = await LivelyMomentsText.experimentReminders(store: store, today: "2026-12-13")
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.kind, .experimentReminder)
        XCTAssertEqual(rows.first?.headline, "Experiment, day 4 of 14")
        XCTAssertTrue(rows.first?.detail.hasPrefix("For two weeks, leave out") == true, rows.first?.detail ?? "")
        XCTAssertEqual(rows.first?.progress?.fraction ?? 0, 4.0 / 14.0, accuracy: 0.001)
        XCTAssertTrue(rows.first?.answers.isEmpty == true)
        let after = await LivelyMomentsText.experimentReminders(store: store, today: "2026-12-24")
        XCTAssertTrue(after.isEmpty, "the two weeks are over")
        XCTAssertEqual(MomentumKind.experimentReminder.tier, 2)
        XCTAssertFalse(MomentumKind.experimentReminder.isRetrospective)
    }
}
