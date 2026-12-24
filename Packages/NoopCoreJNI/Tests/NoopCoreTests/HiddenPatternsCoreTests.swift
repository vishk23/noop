import XCTest
import StrandCore
@testable import WhoopStore
@testable import NoopCore

/// The owner's hidden pattern list as both phones show it: the sentence per find (factor, condition, outcome, when,
/// direction, size), the state in words, the note under a factor that is never suggested, and the owner's answer
/// stored through the core op.
final class HiddenPatternsCoreTests: XCTestCase {
    private func row(feature: String = "alcohol", outcome: String = "recovery", lag: Int = 1, condition: String? = nil,
                     effect: Double = -8.4, state: String = "confirmed", forward: String = "[-7,-9,-8,-6,-10]",
                     suggestable: Bool = true) -> HiddenPatternRow {
        HiddenPatternRow(id: [feature, outcome, String(lag), condition ?? ""].joined(separator: "|"), feature: feature,
                         outcome: outcome, lag: lag, condition: condition, effect: effect, standardized: -0.5,
                         pairs: 31, p: 0.001, foundDay: "2026-06-01", forward: forward, state: state,
                         suggestable: suggestable, computedDay: "2026-12-12")
    }

    private func words(_ rows: [HiddenPatternRow],
                       reactions: [String: HiddenPatternsPass.Reaction] = [:]) -> HiddenPatternsText.Words {
        HiddenPatternsText.words(rows, reactions: reactions) { $0 == "alcohol" ? "Alcohol" : $0 }
    }

    func testTheSentenceNamesFactorOutcomeWhenDirectionAndSize() {
        let r = words([row()]).rows[0]
        XCTAssertEqual(r.sentence, "After \u{201C}Alcohol\u{201D} your Charge the next day was lower, by about 8 points.")
        XCTAssertEqual(r.state, "confirmed")
        XCTAssertEqual(r.stateLabel, "Holds up")
        XCTAssertTrue(r.detail.contains("31 of your days"), r.detail)
        XCTAssertNil(r.note)
        XCTAssertNil(r.reaction)
    }

    func testDerivedFactorsConditionsUnitsAndLags() {
        let late = words([row(feature: HiddenPatternsPass.lateBedtime, outcome: "rhr", lag: 3, effect: 2.47,
                              state: "watching", forward: "[]")]).rows[0]
        XCTAssertEqual(late.sentence,
                       "After a later bedtime than usual your resting heart rate three days later was higher, by about 2 beats a minute.")
        XCTAssertEqual(late.stateLabel, "Watching")
        let early = words([row(feature: HiddenPatternsPass.earlyBedtime, outcome: "sleep_performance",
                               condition: HiddenPatternsPass.shortNight, effect: 15.6)]).rows[0]
        XCTAssertEqual(early.sentence,
                       "After a short night: after an earlier bedtime than usual your sleep performance the next day was higher, by about 16 points.")
        let sleep = words([row(feature: HiddenPatternsPass.trainingStreak, outcome: "sleep_minutes", lag: 2,
                               condition: HiddenPatternsPass.freeEvening, effect: -95.9)]).rows[0]
        XCTAssertTrue(sleep.sentence.hasPrefix("On Friday and Saturday evenings: after the third training day in a row"),
                      sleep.sentence)
        XCTAssertTrue(sleep.sentence.hasSuffix("two days later was lower, by about 96 minutes."), sleep.sentence)
        let hrv = words([row(outcome: "hrv", effect: -3.6)]).rows[0]
        XCTAssertTrue(hrv.sentence.contains("heart rate variability"))
        XCTAssertTrue(hrv.sentence.hasSuffix("by about 4 ms."), hrv.sentence)
    }

    func testEveryStateHasItsWords() {
        let open = words([row(state: "hypothesis", forward: "[-7,-9]")]).rows[0]
        XCTAssertEqual(open.stateLabel, "Checking")
        XCTAssertTrue(open.detail.contains("2 of the five"), open.detail)
        let rejected = words([row(state: "rejected")]).rows[0]
        XCTAssertEqual(rejected.stateLabel, "Did not hold up")
    }

    func testAMedicationCarriesTheNeverSuggestedNote() {
        let r = words([row(feature: "adhd_medication", suggestable: false)]).rows[0]
        XCTAssertNotNil(r.note)
    }

    func testAnEmptyListStillHasItsWords() {
        let w = words([])
        XCTAssertTrue(w.rows.isEmpty)
        XCTAssertFalse(w.empty.isEmpty)
        XCTAssertFalse(w.toggle.isEmpty)
        XCTAssertFalse(w.question.isEmpty)
    }

    func testTheOwnersAnswerIsStoredThroughTheCoreOp() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceHiddenPatterns([row(), row(feature: "caffeine")])
        let answered = await CoreHiddenPatterns.run("coach.patterns.react", args: ["id": "alcohol|recovery|1|",
                                                                                   "reaction": "new"], store: store)
        XCTAssertEqual(answered, #"{"ok":true}"#)
        let served = await CoreHiddenPatterns.run("coach.patterns", args: ["lang": "en"], store: store)
        let json = try XCTUnwrap(served)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let rows = try XCTUnwrap(object["rows"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { ($0["id"] as? String) == "alcohol|recovery|1|" }?["reaction"] as? String, "new")
        XCTAssertNil(rows.first { ($0["id"] as? String) == "caffeine|recovery|1|" }?["reaction"] as? String)
        let unknown = await CoreHiddenPatterns.run("coach.patterns.react", args: [:], store: store)
        XCTAssertEqual(unknown, #"{"ok":false}"#)
        let other = await CoreHiddenPatterns.run("coach.patternsX", args: [:], store: store)
        XCTAssertNil(other)
    }
}
