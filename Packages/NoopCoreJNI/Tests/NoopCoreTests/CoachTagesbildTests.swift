import Foundation
import XCTest
import StrandAnalytics
import WhoopStore
@testable import NoopCore

/// The coach round of 2026-11-28 (Tagesbild): the REPLIES line wherever it stands, the morning note's placeholders,
/// the anchor a card question carries into the chat, and the coach's own words for the Momentum rows. Shared code,
/// so this covers iOS and Android together.
@MainActor
final class CoachTagesbildTests: XCTestCase {

    // MARK: REPLIES

    func testRepliesLineIsTakenEvenWhenASentenceFollowsIt() {
        // The 2026-11-22 brief: a sentence after the line left "REPLIES: …" in the note.
        let reply = "Your body is steady.\n\nREPLIES: Strength session | Easy cardio\n\nLet me get that recorded."
        let split = ForgeCoachNotes.splitReplies(reply)
        XCTAssertEqual(split.replies, ["Strength session", "Easy cardio"])
        XCTAssertFalse(split.text.contains("REPLIES"))
        XCTAssertTrue(split.text.contains("Let me get that recorded."))
    }

    func testBoldRepliesLineIsTaken() {
        let split = ForgeCoachNotes.splitReplies("A short night.\n**REPLIES: Yes | No**")
        XCTAssertEqual(split.replies, ["Yes", "No"])
        XCTAssertEqual(split.text, "A short night.")
    }

    // MARK: Placeholders

    func testPlaceholdersAreFilledFromTheDeviceValues() {
        let values = ForgeNoteFigures.values(charge: 71.4, asleepMinutes: 452, hrv: 44.2, hrvUsual: 50,
                                             rhr: nil, rhrUsual: nil, locale: Locale(identifier: "en_US"))
        let result = ForgeNoteFigures.fill("Charge is {charge} after {sleep} asleep. HRV sits at {hrv}, under your {hrv_usual}.",
                                           values: values)
        XCTAssertEqual(result.text, "Charge is 71% after 7 h 32 min asleep. HRV sits at 44, under your 50.")
        XCTAssertEqual(result.struck, 0)
    }

    func testASentenceWithAMissingOrUnknownPlaceholderIsStruck() {
        let values = ForgeNoteFigures.values(charge: 80, asleepMinutes: nil, hrv: nil, hrvUsual: nil,
                                             rhr: nil, rhrUsual: nil, locale: Locale(identifier: "de_DE"))
        let result = ForgeNoteFigures.fill("Deine Charge liegt bei {charge}. Du hast {sleep} geschlafen. Puls {pulse}.",
                                           values: values)
        // German writes the percent sign after a no-break space.
        XCTAssertEqual(result.text.replacingOccurrences(of: "\u{00A0}", with: " "), "Deine Charge liegt bei 80 %.")
        XCTAssertEqual(result.struck, 2)
    }

    func testAFilledNoteStillPassesTheFigureGuard() {
        let values = ForgeNoteFigures.values(charge: 66, asleepMinutes: 420, hrv: nil, hrvUsual: nil,
                                             rhr: nil, rhrUsual: nil, locale: Locale(identifier: "en_US"))
        let filled = ForgeNoteFigures.fill("You slept {sleep} and start at {charge}.", values: values).text
        let checked = ForgeNoteFigures.filter(filled, sources: Array(values.values), effortOutOf100: true)
        XCTAssertEqual(checked.struck, 0)
        XCTAssertEqual(checked.text, filled)
    }

    func testTheMorningInstructionNamesEveryPlaceholderAndKeepsTheProposalOutOfTheNote() {
        let text = ForgeCoachNotes.morningInstruction(toolsActive: true)
        for p in ForgeNoteFigures.Placeholder.allCases { XCTAssertTrue(text.contains("{\(p.rawValue)}"), p.rawValue) }
        XCTAssertTrue(text.contains("never mentions it"))
        XCTAssertTrue(text.contains("propose_plan"))
    }

    // MARK: Anchor

    func testACardQuestionCarriesTheCardIntoEveryLaterTurn() {
        let context = CoachCardContext(title: "Stress", summary: "Stress 2.1 today, usual 1.4.")
        let question = AICoachEngine.cardQuestion(for: context)
        XCTAssertEqual(question.role, .user)
        XCTAssertTrue(question.text.hasPrefix("Stress"))
        let history = [question, ChatMessage(role: .assistant, text: "A busier day than usual."),
                       ChatMessage(role: .user, text: "Why?")]
        let wire = AICoachEngine.wirePairs(from: history, context: "")
        XCTAssertEqual(wire.count, 3)
        XCTAssertTrue(wire[0].content.contains("Stress 2.1 today, usual 1.4."), "the figures stay in the history")
        XCTAssertEqual(wire[2].content, "Why?")
    }

    func testTheAnchorSurvivesTheTranscriptRoundTrip() throws {
        let m = ChatMessage(role: .user, text: "Q", anchor: "Charge: 71 today")
        let back = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back.anchor, "Charge: 71 today")
        XCTAssertEqual(back.replacingText("Q2").anchor, "Charge: 71 today")
    }

    func testAMomentumRowBecomesACardWithItsOwnFigures() {
        let m = MomentumMessage(kind: .weeklyTrainingGoal, tone: .neutral, headline: "2 sessions to go",
                                detail: "3 days left this week.", actionLine: "A 30 min ride today keeps it on track.")
        let card = MomentumCoachContext.card(m)
        XCTAssertEqual(card.title, "2 sessions to go")
        XCTAssertTrue(card.summary.contains("3 days left this week."))
        XCTAssertTrue(card.summary.contains("A 30 min ride today"))
        XCTAssertEqual(card.requiredPurposes, [.coreBiometrics, .planning])
    }

    // MARK: Momentum words

    private func defaults() -> UserDefaults {
        let name = "coach-tagesbild-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private let row = MomentumMessage(kind: .recoveryRead, tone: .positive, headline: "Charge 82, a strong start",
                                      detail: "Above your usual for the third day.")

    func testWordsAreLaidOverTheRowTheyWereWrittenFor() {
        let d = defaults()
        let day = "2026-11-28"
        _ = MomentumWords.applying([row], day: day, defaults: d)
        let pending = MomentumWords.pending(day: day, defaults: d)
        XCTAssertEqual(pending.map(\.kind), ["recoveryRead"])
        let words = MomentumWords.parse("recoveryRead :: You start the day with 82 in the tank :: Three good mornings in a row.",
                                        templates: pending, effortOutOf100: true)
        XCTAssertEqual(words.count, 1)
        MomentumWords.store(words, day: day, defaults: d)
        let shown = MomentumWords.applying([row], day: day, defaults: d)
        XCTAssertEqual(shown.first?.headline, "You start the day with 82 in the tank")
        XCTAssertEqual(shown.first?.detail, "Three good mornings in a row.")
        XCTAssertTrue(MomentumWords.pending(day: day, defaults: d).isEmpty, "nothing left to word")
        XCTAssertEqual(MomentumWords.templateHeadline(shown[0], day: day, defaults: d), row.headline)
    }

    func testAChangedRowShowsItsTemplateAgain() {
        let d = defaults()
        let day = "2026-11-28"
        _ = MomentumWords.applying([row], day: day, defaults: d)
        MomentumWords.store([.init(kind: "recoveryRead", source: MomentumWords.fingerprint(headline: row.headline, detail: row.detail),
                                   headline: "Coach words", detail: "")], day: day, defaults: d)
        let changed = MomentumMessage(kind: .recoveryRead, tone: .positive, headline: "Charge 64, a steady start",
                                      detail: "Near your usual.")
        XCTAssertEqual(MomentumWords.applying([changed], day: day, defaults: d).first?.headline, changed.headline)
        XCTAssertEqual(MomentumWords.applying([row], day: "2026-11-29", defaults: d).first?.headline, row.headline,
                       "words are kept for their own day only")
    }

    func testWordsWithAFigureTheRowDidNotShowAreDropped() {
        let templates = [MomentumWords.Template(kind: "recoveryRead", headline: row.headline, detail: row.detail)]
        let words = MomentumWords.parse("recoveryRead :: Charge 90 today :: Great.", templates: templates, effortOutOf100: true)
        XCTAssertTrue(words.isEmpty)
        let unknown = MomentumWords.parse("stepGoal :: Walk more :: Now.", templates: templates, effortOutOf100: true)
        XCTAssertTrue(unknown.isEmpty, "only rows the coach was given")
    }

    func testRowsThatChangeByTheHourOrSpeakElsewhereStayTemplates() {
        let d = defaults()
        let steps = MomentumMessage(kind: .stepGoal, tone: .neutral, headline: "3,400 steps to go", detail: "")
        let alert = MomentumMessage(kind: .healthAlert, tone: .critical, headline: "Signals raised", detail: "")
        _ = MomentumWords.applying([steps, alert], day: "2026-11-28", defaults: d)
        XCTAssertTrue(MomentumWords.pending(day: "2026-11-28", defaults: d).isEmpty)
    }

    func testAttemptsAreCappedPerDay() {
        let d = defaults()
        let day = "2026-11-28"
        _ = MomentumWords.applying([row], day: day, defaults: d)
        for _ in 0..<MomentumWords.maxAttemptsPerDay { MomentumWords.noteAttempt(day: day, defaults: d) }
        XCTAssertTrue(MomentumWords.pending(day: day, defaults: d).isEmpty)
    }

    // MARK: One card for today

    private func metric(_ key: String, recovery: Double) -> DailyMetric {
        DailyMetric(day: key, totalSleepMin: 460, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil,
                    restingHr: nil, avgHrv: nil, recovery: recovery, strain: nil, exerciseCount: nil, spo2Pct: nil,
                    skinTempDevC: nil, respRateBpm: nil, steps: nil, activeKcalEst: nil)
    }

    /// While the morning advice decides, Momentum makes no training call of its own: on 2026-11-28 its recovery read
    /// said "primed to push" under advice to take it easy.
    func testMomentumLeavesTrainingToTheAdvice() {
        var i = MomentumBuilder.Inputs()
        i.day = metric("2026-11-28", recovery: 92)
        i.recoveryRead = (headline: "Strong", detail: "Charge is strong.")
        i.weekLoadRatio = 0.7
        i.strainingDaysInARow = 3
        let own = MomentumBuilder.candidates(i)
        XCTAssertTrue(own.contains { $0.kind == .restDayNeeded })
        XCTAssertNotNil(own.first { $0.kind == .recoveryRead }?.actionLine)

        i.adviceDecides = true
        let deferred = MomentumBuilder.candidates(i)
        XCTAssertFalse(deferred.contains { $0.kind == .trainingSuggestion })
        XCTAssertFalse(deferred.contains { $0.kind == .restDayNeeded })
        XCTAssertNil(deferred.first { $0.kind == .recoveryRead }?.actionLine)
    }

    func testEveryAdviceHasAHeadlineAndAReasonAndAStableKey() {
        let reasons: [AdviceReason] = [.safety, .illness, .strainedRecovery, .lowCharge, .strengthWellAbove, .cardioWellAbove,
                                       .bothWellAbove, .planned, .plannedShorter, .behindGoal, .steady, .noNight]
        var keys = Set<String>()
        for reason in reasons {
            let advice = MorningAdviceReading(stance: .easy, reason: reason, state: .ready, limitedLane: nil,
                                              effortBand21: nil, ateTooLittle: false)
            XCTAssertFalse(TrainingGuidanceText.headline(advice).isEmpty)
            XCTAssertFalse(TrainingGuidanceText.reason(advice).isEmpty)
            keys.insert(TrainingGuidanceText.adviceKey(advice))
        }
        XCTAssertEqual(keys.count, reasons.count, "each advice its own key")
        let cardio = MorningAdviceReading(stance: .easy, reason: .cardioWellAbove, state: .ready, limitedLane: nil,
                                          effortBand21: nil, ateTooLittle: false)
        XCTAssertEqual(TrainingGuidanceText.headline(cardio), "Strength rather than cardio today",
                       "the headline names the lane the reason is about")
    }

    /// The coach's words stand under the advice they were written for and nowhere else.
    func testAdviceWordsBelongToTheirAdvice() {
        let d = defaults()
        TodayAdviceWords.store(text: "Your week was cardio heavy.", messageId: "m1", adviceKey: "easy|cardioWellAbove|ready",
                               day: "2026-11-28", defaults: d)
        XCTAssertEqual(TodayAdviceWords.load(day: "2026-11-28", adviceKey: "easy|cardioWellAbove|ready", defaults: d)?.messageId, "m1")
        XCTAssertNil(TodayAdviceWords.load(day: "2026-11-28", adviceKey: "push|behindGoal|ready", defaults: d),
                     "advice changed in the day: the fixed reason again")
        XCTAssertNil(TodayAdviceWords.load(day: "2026-11-29", adviceKey: "easy|cardioWellAbove|ready", defaults: d))
    }

    func testTheMorningNoteIsToldToExplainTheAdviceNotRepeatIt() {
        let text = ForgeCoachNotes.morningInstruction(toolsActive: true)
        XCTAssertTrue(text.contains("TODAY'S ADVICE"))
        XCTAssertTrue(text.contains("Never contradict it"))
    }

    func testGoalCheckInIsNotReworded() {
        XCTAssertFalse(MomentumWords.wordedKinds.contains(.goalCheckIn))
    }

    func testTheCyclePhaseIsNeverKeptForTheCoachWithoutConsent() {
        let d = defaults()
        let day = "2026-11-28"
        let cycle = MomentumMessage(kind: .cyclePhase, tone: .neutral, headline: "Luteal phase", detail: "Day 22 to 24.")
        // Tracking on and in the audience, but no consent: the row stays a template and never reaches the coach.
        d.set("female", forKey: "profile.sex")
        d.set(true, forKey: CycleAwarenessPrefs.key)
        _ = MomentumWords.applying([row, cycle], day: day, defaults: d)
        XCTAssertEqual(MomentumWords.pending(day: day, defaults: d).map(\.kind), ["recoveryRead"])
        // With the consent it may be worded.
        d.set(true, forKey: CycleAwarenessPrefs.coachConsentKey)
        _ = MomentumWords.applying([row, cycle], day: day, defaults: d)
        XCTAssertEqual(Set(MomentumWords.pending(day: day, defaults: d).map(\.kind)), ["recoveryRead", "cyclePhase"])
        // Withdrawn again: the row kept earlier is not sent.
        d.set(false, forKey: CycleAwarenessPrefs.coachConsentKey)
        XCTAssertEqual(MomentumWords.pending(day: day, defaults: d).map(\.kind), ["recoveryRead"])
        // And the consent alone, with tracking off, is not enough.
        d.set(true, forKey: CycleAwarenessPrefs.coachConsentKey)
        d.set(false, forKey: CycleAwarenessPrefs.key)
        XCTAssertEqual(MomentumWords.pending(day: day, defaults: d).map(\.kind), ["recoveryRead"])
    }

    func testAndroidHandsInTheSameGateBeforeTheCoachRuns() {
        let d = defaults()
        let day = "2026-11-28"
        let cycle = MomentumMessage(kind: .cyclePhase, tone: .neutral, headline: "Luteal phase", detail: "Day 22 to 24.")
        CoreCycle.storeCoachGate(sex: "female", bodyFormulaSex: "", trackingOn: true, context: "", consent: false, defaults: d)
        _ = MomentumWords.applying([cycle], day: day, defaults: d)
        XCTAssertTrue(MomentumWords.pending(day: day, defaults: d).isEmpty)
        CoreCycle.storeCoachGate(sex: "female", bodyFormulaSex: "", trackingOn: true, context: "", consent: true, defaults: d)
        XCTAssertTrue(CycleAwarenessPrefs.coachMayReadPhase(d))
        // Hormonal contraception switches every phase reading off, the consent with it.
        CoreCycle.storeCoachGate(sex: "female", bodyFormulaSex: "", trackingOn: true, context: "hormonal", consent: true,
                                 defaults: d)
        XCTAssertFalse(CycleAwarenessPrefs.coachMayReadPhase(d))
    }
}
