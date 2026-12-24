import XCTest
import StrandAnalytics
import WhoopStore
@testable import StrandCore

/// The suggestion rules (memory coach plan, package 8): only confirmed steerable patterns, at most one a week, none
/// while one waits, rests after "not now" and "not for me", up to three experiments that never share a factor or an
/// outcome, answers only where they apply, and a judged experiment after its last outcome day.
final class PatternSuggestionsTests: XCTestCase {
    private func pattern(_ feature: String, outcome: String = "recovery", effect: Double = -8,
                         standardized: Double = -0.6, state: String = "confirmed", suggestable: Bool = true,
                         p: Double = 0.001) -> HiddenPatternRow {
        HiddenPatternRow(id: "\(feature)|\(outcome)|1|", feature: feature, outcome: outcome, lag: 1, condition: nil,
                         effect: effect, standardized: standardized, pairs: 30, p: p, foundDay: "2026-10-01",
                         forward: "[-7,-9,-8,-6,-10]", state: state, suggestable: suggestable,
                         computedDay: "2026-12-01")
    }

    private func experiment(_ p: HiddenPatternRow, state: PatternSuggestions.State, offered: String = "2026-11-01",
                            decided: String? = nil) -> PatternExperimentRow {
        PatternExperimentRow(id: p.id, feature: p.feature, outcome: p.outcome, lag: p.lag, condition: nil,
                             intended: PatternSuggestions.intended(for: p), state: state.rawValue, offeredDay: offered,
                             decidedDay: decided)
    }

    func testOnlySteerableFactorsAreSuggested() {
        XCTAssertTrue(PatternSuggestions.isSteerable("alcohol"))
        XCTAssertTrue(PatternSuggestions.isSteerable("caffeine_late"))
        XCTAssertTrue(PatternSuggestions.isSteerable(HiddenPatternsPass.lateBedtime))
        XCTAssertTrue(PatternSuggestions.isSteerable(HiddenPatternsPass.lowSteps))
        XCTAssertFalse(PatternSuggestions.isSteerable(HiddenPatternsPass.shortNight), "follows from other things")
        XCTAssertFalse(PatternSuggestions.isSteerable(HiddenPatternsPass.freeEvening), "the calendar")
        XCTAssertFalse(PatternSuggestions.isSteerable("adhd_medication"))
        if let cycle = JournalBehaviourCatalog.behaviours(in: .cycle).first {
            XCTAssertFalse(PatternSuggestions.isSteerable(cycle.id))
        }
        if let body = JournalBehaviourCatalog.behaviours(in: .body).first {
            XCTAssertFalse(PatternSuggestions.isSteerable(body.id), "being ill is not a suggestion")
        }
    }

    func testTheIntentionFollowsTheEffectAndTheOutcomesDirection() {
        XCTAssertFalse(PatternSuggestions.intended(for: pattern("alcohol", effect: -8)), "leave out what costs Charge")
        XCTAssertTrue(PatternSuggestions.intended(for: pattern(HiddenPatternsPass.highSteps, effect: 6)))
        XCTAssertFalse(PatternSuggestions.intended(for: pattern("alcohol", outcome: "rhr", effect: 3)),
                       "a higher resting heart rate is worse")
        XCTAssertTrue(PatternSuggestions.intended(for: pattern("magnesium", outcome: "rhr", effect: -2)))
    }

    func testTheStrongestConfirmedSteerablePatternIsOffered() {
        let patterns = [pattern("alcohol", standardized: -0.5),
                        pattern("caffeine_late", outcome: "hrv", standardized: -0.9),
                        pattern("adhd_medication", outcome: "rhr", standardized: 2, suggestable: false),
                        pattern(HiddenPatternsPass.shortNight, outcome: "hrv", standardized: -1.5),
                        pattern("magnesium", outcome: "sleep_performance", standardized: 1.4, state: "hypothesis")]
        let offer = PatternSuggestions.nextOffer(patterns: patterns, experiments: [], today: "2026-12-12")
        XCTAssertEqual(offer?.feature, "caffeine_late")
        XCTAssertEqual(offer?.state, "offered")
        XCTAssertEqual(offer?.offeredDay, "2026-12-12")
        XCTAssertEqual(offer?.intended, false)
    }

    func testOneOfferAWeekAndNoneWhileOneWaits() {
        let a = pattern("alcohol"), b = pattern("caffeine_late", outcome: "hrv")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a, b], experiments: [experiment(a, state: .offered)],
                                                  today: "2026-12-30"), "one still waits for an answer")
        let declined = experiment(a, state: .notForMe, offered: "2026-12-08", decided: "2026-12-08")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a, b], experiments: [declined], today: "2026-12-12"))
        XCTAssertEqual(PatternSuggestions.nextOffer(patterns: [a, b], experiments: [declined], today: "2026-12-15")?.id,
                       b.id)
    }

    func testAConditionalFindIsNotOffered() {
        // "On Friday and Saturday evenings" cannot become "every day" (review B2).
        let c = HiddenPatternRow(id: "alcohol|recovery|1|freeEvening", feature: "alcohol", outcome: "recovery", lag: 1,
                                 condition: "freeEvening", effect: -8, standardized: -0.9, pairs: 30, p: 0.001,
                                 foundDay: "2026-10-01", forward: "[-7,-9,-8,-6,-10]", state: "confirmed",
                                 suggestable: true, computedDay: "2026-12-01")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [c], experiments: [], today: "2026-12-12"))
    }

    func testTheSameRelationAtAnotherLagIsNotOfferedAgain() {
        // One experiment per factor and outcome, whatever lag found it (review B3).
        let one = pattern("alcohol")
        let two = HiddenPatternRow(id: "alcohol|recovery|2|", feature: "alcohol", outcome: "recovery", lag: 2,
                                   condition: nil, effect: -8, standardized: -0.9, pairs: 30, p: 0.001,
                                   foundDay: "2026-11-01", forward: "[-7,-9,-8,-6,-10]", state: "confirmed",
                                   suggestable: true, computedDay: "2026-12-01")
        let tried = experiment(one, state: .kept, offered: "2026-10-10", decided: "2026-10-30")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [two], experiments: [tried], today: "2026-12-12"))
    }

    func testAWayRoundTwoWeeksCannotTestIsNotOffered() {
        // "One hard day a week" gives two kept days at most (review B4).
        let hard = pattern(HiddenPatternsPass.hardDay, effect: 6, standardized: 0.9)
        XCTAssertTrue(PatternSuggestions.intended(for: hard))
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [hard], experiments: [], today: "2026-12-12"))
        XCTAssertFalse(PatternSuggestions.isTestable(HiddenPatternsPass.lowSteps, intended: true))
        XCTAssertTrue(PatternSuggestions.isTestable(HiddenPatternsPass.lowSteps, intended: false))
    }

    func testTheWeekEndsOnTheSeventhDayExactly() {
        let a = pattern("alcohol"), b = pattern("caffeine_late", outcome: "hrv")
        let declined = experiment(a, state: .notForMe, offered: "2026-12-08", decided: "2026-12-08")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a, b], experiments: [declined], today: "2026-12-14"),
                     "six days after the last offer")
        XCTAssertEqual(PatternSuggestions.nextOffer(patterns: [a, b], experiments: [declined], today: "2026-12-15")?.id,
                       b.id, "seven days after it")
    }

    func testNotNowRestsFourWeeksAndNotForMeNinetyDays() {
        let a = pattern("alcohol")
        let later = experiment(a, state: .notNow, offered: "2026-11-01", decided: "2026-11-01")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a], experiments: [later], today: "2026-11-28"))
        XCTAssertEqual(PatternSuggestions.nextOffer(patterns: [a], experiments: [later], today: "2026-11-29")?.id, a.id)
        let no = experiment(a, state: .notForMe, offered: "2026-09-01", decided: "2026-09-01")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a], experiments: [no], today: "2026-11-29"))
        XCTAssertEqual(PatternSuggestions.nextOffer(patterns: [a], experiments: [no], today: "2026-11-30")?.id, a.id)
        for state in [PatternSuggestions.State.running, .finished, .kept, .dropped] {
            XCTAssertNil(PatternSuggestions.nextOffer(patterns: [a], experiments: [experiment(a, state: state)],
                                                      today: "2027-06-01"), "\(state) is never offered again")
        }
    }

    func testRunningExperimentsBlockTheSameFactorAndOutcomeAndCapAtThree() {
        let running = [experiment(pattern("alcohol"), state: .running),
                       experiment(pattern("caffeine_late", outcome: "hrv"), state: .running)]
        let sameOutcome = pattern("magnesium")
        let sameFactor = pattern("alcohol", outcome: "rhr", effect: 3)
        let free = pattern(HiddenPatternsPass.lowSteps, outcome: "sleep_performance")
        XCTAssertEqual(PatternSuggestions.nextOffer(patterns: [sameOutcome, sameFactor, free], experiments: running,
                                                    today: "2026-12-12")?.id, free.id)
        let three = running + [experiment(free, state: .running)]
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [pattern("x", outcome: "deep_share")], experiments: three,
                                                  today: "2026-12-12"))
    }

    func testAnswersApplyOnlyWhereTheyFit() {
        let a = pattern("alcohol")
        let offered = experiment(a, state: .offered)
        let tried = PatternSuggestions.applying(.tryIt, to: offered, others: [offered], today: "2026-12-12")
        XCTAssertEqual(tried?.state, "running")
        XCTAssertEqual(tried?.startDay, "2026-12-12")
        XCTAssertEqual(tried?.endDay, "2026-12-25", "fourteen days, both ends counted")
        XCTAssertNil(PatternSuggestions.applying(.keep, to: offered, others: [], today: "2026-12-12"))
        XCTAssertNil(PatternSuggestions.applying(.notNow, to: tried!, others: [], today: "2026-12-12"))
        let no = PatternSuggestions.applying(.notForMe, to: offered, others: [], reason: "  I work nights  ",
                                             today: "2026-12-12")
        XCTAssertEqual(no?.state, "notForMe")
        XCTAssertEqual(no?.reason, "I work nights")
        XCTAssertNil(PatternSuggestions.applying(.notForMe, to: offered, others: [], reason: "  ", today: "2026-12-12")?
            .reason)
        XCTAssertEqual(PatternSuggestions.applying(.stop, to: tried!, others: [], today: "2026-12-13")?.state, "dropped")
        var finished = tried!
        finished.state = "finished"
        XCTAssertEqual(PatternSuggestions.applying(.keep, to: finished, others: [], today: "2026-12-28")?.state, "kept")
        XCTAssertEqual(PatternSuggestions.applying(.drop, to: finished, others: [], today: "2026-12-28")?.state,
                       "dropped")
    }

    func testTryingRespectsTheRunningOnes() {
        let running = [experiment(pattern("alcohol"), state: .running),
                       experiment(pattern("caffeine_late", outcome: "hrv"), state: .running),
                       experiment(pattern(HiddenPatternsPass.lowSteps, outcome: "rhr"), state: .running)]
        let fourth = experiment(pattern("magnesium", outcome: "deep_share"), state: .offered)
        XCTAssertNil(PatternSuggestions.applying(.tryIt, to: fourth, others: running + [fourth], today: "2026-12-12"))
        let clash = experiment(pattern("alcohol", outcome: "deep_share"), state: .offered)
        XCTAssertNil(PatternSuggestions.applying(.tryIt, to: clash, others: Array(running.prefix(1)) + [clash],
                                                 today: "2026-12-12"))
    }

    func testAnExperimentIsJudgedOnlyAfterItsLastOutcomeDay() {
        var e = experiment(pattern("alcohol"), state: .running)
        e.startDay = "2026-12-01"
        e.endDay = "2026-12-14"
        var input = HiddenPatterns.Input()
        input.days = (0..<20).map { WeeklyDigestEngine.addDays("2026-11-28", $0) }
        XCTAssertTrue(PatternSuggestions.judging([e], input: input, today: "2026-12-15").isEmpty, "the lag day is today")
        let judged = PatternSuggestions.judging([e], input: input, today: "2026-12-16")
        XCTAssertEqual(judged.first?.state, "finished")
        XCTAssertEqual(judged.first?.verdict, "tooFewDays")
    }

    func testProgressCountsTheDaysSoFar() {
        var e = experiment(pattern("alcohol"), state: .running)
        e.startDay = "2026-12-01"
        e.endDay = "2026-12-14"
        var input = HiddenPatterns.Input()
        input.days = (0..<20).map { WeeklyDigestEngine.addDays("2026-12-01", $0) }
        input.features["alcohol"] = ["2026-12-01": false, "2026-12-02": true, "2026-12-03": false, "2026-12-09": false]
        let p = PatternSuggestions.progress(e, input: input, today: "2026-12-03")
        XCTAssertEqual(p?.day, 3)
        XCTAssertEqual(p?.kept, 2)
        XCTAssertEqual(p?.known, 3)
    }

    func testTheRunOffersAndAnAnswerIsStored() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "dev", registeredWhoopIds: ["dev"])
        try await store.replaceHiddenPatterns([pattern("alcohol")])
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let changed = await PatternSuggestions.run(reader: reader, now: now)
        XCTAssertTrue(changed)
        let stored = try await store.patternExperiments()
        XCTAssertEqual(stored.map(\.state), ["offered"])
        let again = await PatternSuggestions.run(reader: reader, now: now)
        XCTAssertFalse(again, "nothing new while the offer waits")
        let answered = await PatternSuggestions.answer(store: store, id: stored[0].id, action: .tryIt, now: now)
        XCTAssertEqual(answered?.state, "running")
        let missing = await PatternSuggestions.answer(store: store, id: "nope", action: .tryIt, now: now)
        XCTAssertNil(missing)
        let after = try await store.patternExperiments()
        XCTAssertEqual(after.first?.state, "running")
        // The daily run keeps the days kept so far on the row, so the card never reads the history.
        let tomorrow = now.addingTimeInterval(86_400)
        let wroteProgress = await PatternSuggestions.run(reader: reader, now: tomorrow)
        XCTAssertTrue(wroteProgress)
        let progressed = try await store.patternExperiments().first
        XCTAssertEqual(progressed?.keptDays, 0)
        XCTAssertEqual(progressed?.knownDays, 0)
        XCTAssertEqual(progressed?.state, "running")
        let wroteAgain = await PatternSuggestions.run(reader: reader, now: tomorrow)
        XCTAssertFalse(wroteAgain, "unchanged progress is not written")
    }

    /// The whole path on a synthetic history: a confirmed pattern is offered, tried for two weeks in which the wearer
    /// leaves the factor out, judged against similar days before as helped, and kept.
    func testAFullRunFromPatternToKeptHabit() {
        var noise: UInt64 = 99
        func next() -> Double {
            noise = noise &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(noise >> 11) / Double(1 << 53)
        }
        func normal() -> Double { (0..<12).reduce(0.0) { acc, _ in acc + next() } - 6 }
        let count = 240
        let days = (0..<count).map { WeeklyDigestEngine.addDays("2026-05-01", $0) }
        let p = pattern("alcohol", effect: -10)
        guard var offer = PatternSuggestions.nextOffer(patterns: [p], experiments: [], today: days[count - 20]) else {
            return XCTFail("no offer")
        }
        offer = PatternSuggestions.applying(.tryIt, to: offer, others: [offer], today: days[count - 18])!
        let startIndex = count - 18
        var present: [Bool] = []
        for i in 0..<count {
            let r = next()
            present.append(i >= startIndex && i < startIndex + 14 ? false : r < 0.4)
        }
        var input = HiddenPatterns.Input()
        input.days = days
        input.contextDimensions = [.init("charge"), .init("hrv"), .init("sleep")]
        var charge: [Double] = []
        for i in 0..<count {
            var c = 60 + 6 * normal()
            if i > 0, present[i - 1] { c -= 10 }
            charge.append(c)
            input.context[days[i]] = [c, 50 + 6 * normal(), 420 + 30 * normal()]
        }
        input.features["alcohol"] = Dictionary(uniqueKeysWithValues: (0..<count).map { (days[$0], present[$0]) })
        input.outcomes["recovery"] = Dictionary(uniqueKeysWithValues: (0..<count).map { (days[$0], charge[$0]) })
        XCTAssertTrue(PatternSuggestions.judging([offer], input: input, today: days[startIndex + 14]).isEmpty,
                      "the last outcome day has not passed")
        let judged = PatternSuggestions.judging([offer], input: input, today: days[startIndex + 15])
        XCTAssertEqual(judged.first?.verdict, "helped", "\(judged)")
        XCTAssertEqual(judged.first?.keptDays, 14)
        let kept = PatternSuggestions.applying(.keep, to: judged[0], others: judged, today: days[startIndex + 16])
        XCTAssertEqual(kept?.state, "kept")
        XCTAssertNil(PatternSuggestions.nextOffer(patterns: [p], experiments: [kept!], today: days[count - 1]),
                     "a kept suggestion is never offered again")
    }
}
