import XCTest
import StrandAnalytics
@testable import NoopCore

/// Pins the coach's own messages (`CoachMessagePlan`, messages page plan C): the weekly budget, each kind's gap and
/// mute, which fact is asked about, which pattern is new, and that words with a figure nobody computed are dropped.
final class CoachMessagePlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_764_460_800)
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "CoachMessagePlanTests-\(UUID().uuidString)")
    }

    private func sent(_ kind: AppMessageKind, daysAgo: Double) -> CoachMessagePlan.Sent {
        CoachMessagePlan.Sent(kind: kind.rawValue, at: now.timeIntervalSince1970 - daysAgo * 86_400)
    }

    func testTheWeekHoldsFiveMessagesAtMost() {
        let five = (0..<5).map { sent(.coachPattern, daysAgo: Double($0) + 0.5) }
        XCTAssertFalse(CoachMessagePlan.allowed(.coachQuestion, sent: five, annoyed: 0, now: now))
        XCTAssertTrue(CoachMessagePlan.allowed(.coachQuestion, sent: Array(five.prefix(4)), annoyed: 0, now: now))
    }

    func testAKindWaitsLongerAfterAnnoyingAndStopsAfterTwice() {
        let last = [sent(.coachQuestion, daysAgo: 5)]
        XCTAssertTrue(CoachMessagePlan.allowed(.coachQuestion, sent: last, annoyed: 0, now: now))
        XCTAssertFalse(CoachMessagePlan.allowed(.coachQuestion, sent: last, annoyed: 1, now: now))
        XCTAssertFalse(CoachMessagePlan.allowed(.coachQuestion, sent: [], annoyed: 2, now: now))
        XCTAssertFalse(CoachMessagePlan.allowed(.coachQuestion, sent: [sent(.coachQuestion, daysAgo: 1)], annoyed: 0, now: now))
    }

    func testAnInjuryIsAskedAboutFiveToTenDaysLaterOnce() {
        func fact(_ id: String, daysAgo: Double, injury: Bool = true, inForce: Bool = true) -> CoachMessagePlan.Fact {
            CoachMessagePlan.Fact(id: id, text: "Left knee hurts", isInjury: injury,
                                  mentioned: now.addingTimeInterval(-daysAgo * 86_400), inForce: inForce)
        }
        XCTAssertNil(CoachMessagePlan.question(facts: [fact("a", daysAgo: 3)], asked: [], now: now))
        XCTAssertNil(CoachMessagePlan.question(facts: [fact("a", daysAgo: 12)], asked: [], now: now))
        XCTAssertNil(CoachMessagePlan.question(facts: [fact("a", daysAgo: 6, injury: false)], asked: [], now: now))
        XCTAssertNil(CoachMessagePlan.question(facts: [fact("a", daysAgo: 6, inForce: false)], asked: [], now: now))
        XCTAssertNil(CoachMessagePlan.question(facts: [fact("a", daysAgo: 6)], asked: ["a"], now: now))
        let c = CoachMessagePlan.question(facts: [fact("a", daysAgo: 6), fact("b", daysAgo: 8)], asked: [], now: now)
        XCTAssertEqual(c?.factId, "b")
        XCTAssertEqual(c?.kind, .coachQuestion)
        XCTAssertTrue(c?.evidence.first?.contains("Left knee hurts") ?? false)
    }

    func testAPatternIsToldOnceAndNeverAfterItWasCalledUntrue() {
        let e = CoachJournalPatternAnalyzer.WindowEvidence(identifier: "90 days", sentence: "", correctedP: 0.02,
                                                          sampleCount: 30, question: "Alcohol", lag: 1,
                                                          meanWith: 41.4, meanWithout: 63.2)
        let key = CoachMessagePlan.patternKey(e)
        XCTAssertEqual(key, "Alcohol|1|down")
        let c = CoachMessagePlan.pattern([e], announced: [], refuted: [])
        XCTAssertEqual(c?.patternKey, key)
        XCTAssertTrue(c?.evidence.joined().contains("41") ?? false)
        XCTAssertNil(CoachMessagePlan.pattern([e], announced: [key], refuted: []))
        XCTAssertNil(CoachMessagePlan.pattern([e], announced: [], refuted: [key]))
        let shortWindow = CoachJournalPatternAnalyzer.WindowEvidence(identifier: "28 days", sentence: "", correctedP: 0.02,
                                                                    sampleCount: 30, question: "Alcohol")
        XCTAssertNil(CoachMessagePlan.pattern([shortWindow], announced: [], refuted: []))
    }

    func testWordsWithAFigureNobodyComputedAreDropped() {
        let evidence = ["Days with “Alcohol” in the journal: Charge 41 on average.", "Days without it: Charge 63 on average."]
        let kept = CoachMessagePlan.words("Alcohol and your mornings\nOn those days your Charge sat near 41.",
                                          evidence: evidence, defaults: defaults)
        XCTAssertEqual(kept?.title, "Alcohol and your mornings")
        XCTAssertNil(CoachMessagePlan.words("Alcohol and your mornings\nYour Charge fell by 25 on those days.",
                                            evidence: evidence, defaults: defaults))
        XCTAssertNil(CoachMessagePlan.words("Only one line", evidence: evidence, defaults: defaults))
    }

    func testFeedbackMutesAKindAndSetsAFactOrPatternAside() {
        let question = CoachMessagePlan.Draft(kind: .coachQuestion, id: "q", title: "t", body: "b", evidence: [],
                                              factId: "fact-1", patternKey: nil, at: now.timeIntervalSince1970)
        let pattern = CoachMessagePlan.Draft(kind: .coachPattern, id: "p", title: "t", body: "b", evidence: [],
                                             factId: nil, patternKey: "Alcohol|1|down", at: now.timeIntervalSince1970)
        CoachMessagePlan.record(question, defaults: defaults)
        CoachMessagePlan.record(pattern, defaults: defaults)
        CoachMessagePlan.apply(.annoying, id: "q", defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: CoachMessagePlan.annoyedKey(.coachQuestion)), 1)
        CoachMessagePlan.apply(.opened, id: "q", defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: CoachMessagePlan.annoyedKey(.coachQuestion)), 0)
        CoachMessagePlan.apply(.annoying, id: "q", defaults: defaults)
        CoachMessagePlan.apply(.annoying, id: "q", defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: CoachMessagePlan.annoyedKey(.coachQuestion)), 2)
        XCTAssertEqual(CoachMessagePlan.apply(.notTrue, id: "q", defaults: defaults), "fact-1")
        XCTAssertNil(CoachMessagePlan.apply(.notTrue, id: "p", defaults: defaults))
        XCTAssertEqual(CoachMessagePlan.load([String].self, CoachMessagePlan.refutedPatternsKey, defaults), ["Alcohol|1|down"])
        XCTAssertEqual(CoachMessagePlan.load([String].self, CoachMessagePlan.askedFactsKey, defaults), ["fact-1"])
        XCTAssertEqual(CoachMessagePlan.load([CoachMessagePlan.Sent].self, CoachMessagePlan.sentKey, defaults)?.count, 2)
    }

    func testOnlyThePlanOfferMayNotify() {
        XCTAssertEqual(AppMessageKind.coachPlan.priority, .important)
        XCTAssertEqual(AppMessageKind.coachQuestion.priority, .info)
        XCTAssertEqual(AppMessageKind.coachPattern.priority, .info)
        XCTAssertTrue(AppMessageKind.coachPattern.fromCoach)
    }
}
