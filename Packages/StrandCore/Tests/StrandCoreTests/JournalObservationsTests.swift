import XCTest
@testable import StrandCore
import WhoopStore

final class JournalObservationsTests: XCTestCase {

    private let day = "2026-12-01"
    private let resolver = JournalWordingResolver(decisions: [])

    private func at(_ day: String, _ hour: Double) -> Int {
        Int(StoreReader.localDay(fromKey: day)!.timeIntervalSince1970 + hour * 3600)
    }

    private func row(_ question: String, _ yes: Bool, day: String? = nil, value: Double? = nil) -> JournalEntry {
        JournalEntry(day: day ?? self.day, question: question, answeredYes: yes, notes: nil, numericValue: value)
    }

    private func event(_ id: String, ts: Int? = nil, amount: Double? = nil, unit: String? = "mg", answer: Bool = true,
                       source: String = JournalEvent.Source.manual, scale: Int? = nil, updated: Int = 1,
                       origin: JournalEvent.Origin? = nil, day: String? = nil) -> JournalEvent {
        JournalEvent(behaviourId: id, day: day ?? self.day, ts: ts, amount: amount, unit: amount == nil ? nil : unit,
                     scale: scale, answer: answer, source: source, prefillOrigin: origin, createdTs: updated,
                     updatedTs: updated)
    }

    private func build(imported: [JournalEntry] = [], native: [JournalEntry] = [], events: [JournalEvent] = [],
                       resolver: JournalWordingResolver? = nil, onsets: [String: Int] = [:]) -> [String: JournalObservation] {
        JournalObservations.byBehaviour(
            JournalObservations.build(imported: imported, native: native, events: events,
                                      resolver: resolver ?? self.resolver, sleepOnsetByDay: onsets), day: day)
    }

    // MARK: - Oracle against the old reader

    /// With nothing sorted by hand, every wording that has its own entry answers exactly as the old reader did:
    /// an unknown wording stays itself, a known one alone on its day carries the same yes, no and number.
    func testOldRowsAnswerAsTheOldReaderDid() {
        let wordings = ["Did you walk the dog?", "Hund gefüttert?", "Koffein konsumiert?", "Fleisch konsumiert?",
                        "Did you use a sauna?", "Single?", "Something new"]
        var imported: [JournalEntry] = []
        var native: [JournalEntry] = []
        var seed: UInt64 = 42
        func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed >> 33 }
        for d in 1...20 {
            let dayKey = String(format: "2026-11-%02d", d)
            for wording in wordings where next() % 3 != 0 {
                let entry = row(wording, next() % 2 == 0, day: dayKey, value: next() % 4 == 0 ? Double(next() % 300) : nil)
                if next() % 5 == 0 { native.append(entry) } else { imported.append(entry) }
                if next() % 7 == 0 { imported.append(row(wording, next() % 2 == 0, day: dayKey)) }
            }
        }
        let old = JournalRead.fold(imported: imported, native: native, aliases: [:])
        let new = JournalObservations.build(imported: imported, native: native, events: [], resolver: resolver)
            .filter { $0.provenance != .derived }
        let byKey = Dictionary(uniqueKeysWithValues: new.map { ($0.day + "|" + $0.behaviourId, $0) })
        XCTAssertFalse(old.isEmpty)
        for entry in old {
            let id: String
            switch resolver.resolve(entry.question) {
            case .behaviour(let b, _): id = b
            case .unknown: id = JournalObservations.unknownKey(for: entry.question)
            case .ignored: XCTFail("nothing is ignored here"); continue
            }
            let observation = byKey[entry.day + "|" + id]
            XCTAssertEqual(observation?.answer, entry.answeredYes, "\(entry.day) \(entry.question)")
            XCTAssertEqual(observation?.amount, entry.answeredYes ? entry.numericValue : nil, "\(entry.day) \(entry.question)")
            XCTAssertEqual(observation?.wordings, [entry.question])
        }
        XCTAssertEqual(new.count, old.count, "one answer per old entry when every wording has its own behaviour")
    }

    // MARK: - Precedence

    func testTheWearersNoBeatsAMeasuredYes() {
        let obs = build(events: [event("caffeine", ts: at(day, 9), amount: 80, source: JournalEvent.Source.appleHealth),
                                 event("caffeine", answer: false)])
        XCTAssertEqual(obs["caffeine"]?.answer, false)
        XCTAssertEqual(obs["caffeine"]?.provenance, .wearer)
    }

    func testTheSameCoffeeFromTwoSourcesCountsOnceAndAnotherOneAdds() {
        let obs = build(events: [
            event("caffeine", ts: at(day, 9), amount: 80),
            event("caffeine", ts: at(day, 9.2), amount: 90, source: JournalEvent.Source.appleHealth),
            event("caffeine", ts: at(day, 15), amount: 35, source: JournalEvent.Source.appleHealth),
        ])
        let caffeine = obs["caffeine"]
        XCTAssertEqual(caffeine?.amount, 115)
        XCTAssertEqual(caffeine?.count, 2)
        XCTAssertEqual(caffeine?.firstTs, at(day, 9))
        XCTAssertEqual(caffeine?.lastTs, at(day, 15))
        XCTAssertEqual(caffeine?.provenance, .wearer)
    }

    func testTwoEntriesFromTheWearerAtTheSameTimeAreTwo() {
        let obs = build(events: [event("caffeine", ts: at(day, 9), amount: 60), event("caffeine", ts: at(day, 9), amount: 60)])
        XCTAssertEqual(obs["caffeine"]?.amount, 120)
    }

    func testAnOldAnswerBeatsMeasuredDataAndKeepsItsTimes() {
        let obs = build(imported: [row("Koffein konsumiert?", false)],
                        events: [event("caffeine", ts: at(day, 9), amount: 80, source: JournalEvent.Source.appleHealth)])
        XCTAssertEqual(obs["caffeine"]?.answer, false)
        XCTAssertEqual(obs["caffeine"]?.provenance, .imported)
        let yes = build(native: [row("Koffein konsumiert?", true, value: 150)],
                        events: [event("caffeine", ts: at(day, 9), amount: 80, source: JournalEvent.Source.appleHealth)])
        XCTAssertEqual(yes["caffeine"]?.amount, 150, "the wearer's own number wins")
        XCTAssertEqual(yes["caffeine"]?.lastTs, at(day, 9))
        XCTAssertEqual(yes["caffeine"]?.provenance, .legacyNative)
    }

    func testMeasuredDataAloneAnswers() {
        let obs = build(events: [event("meditation", amount: 10, unit: "minutes", source: JournalEvent.Source.appleHealth)])
        XCTAssertEqual(obs["meditation"]?.answer, true)
        XCTAssertEqual(obs["meditation"]?.durationMinutes, 10)
        XCTAssertEqual(obs["meditation"]?.provenance, .measured)
    }

    func testSeveralWordingsOfOneBehaviourFoldAndNoopsOwnRowWins() {
        let folded = build(imported: [row("Magnesium eingenommen?", false), row("Ein Magnesiumpräparat eingenommen?", true),
                                      row("Did you take magnesium?", false)])
        XCTAssertEqual(folded["magnesium"]?.answer, true)
        XCTAssertEqual(folded["magnesium"]?.wordings.count, 3)
        let native = build(imported: [row("Ein Magnesiumpräparat eingenommen?", true)],
                           native: [row("Did you take magnesium?", false)])
        XCTAssertEqual(native["magnesium"]?.answer, false)
        XCTAssertEqual(native["magnesium"]?.provenance, .legacyNative)
    }

    /// Two wordings of one behaviour on one day ask about the same thing, so their numbers never add up: an
    /// export that asked the same dose twice still reads as one dose, the larger one.
    func testTwoWordingsOnOneDayTakeTheLargerAmountNotTheSum() {
        let folded = build(imported: [row("Magnesium eingenommen?", true, value: 200),
                                      row("Ein Magnesiumpräparat eingenommen?", true, value: 300)])
        XCTAssertEqual(folded["magnesium"]?.amount, 300)
        // Separate intakes from the event store still add up.
        let intakes = build(events: [event("magnesium", ts: at(day, 8), amount: 200),
                                     event("magnesium", ts: at(day, 20), amount: 300)])
        XCTAssertEqual(intakes["magnesium"]?.amount, 500)
    }

    func testTheWearersDecisionsOverrideTheTableAndCanIgnore() {
        let decisions = JournalWordingResolver(decisions: [
            JournalWordingDecision(wordingNorm: "single?", wording: "Single?", behaviourId: nil, origin: .user, decidedTs: 1),
            JournalWordingDecision(wordingNorm: "hund ausgeführt?", wording: "Hund ausgeführt?", behaviourId: "outdoors",
                                   origin: .user, decidedTs: 1),
        ])
        let obs = build(imported: [row("Single?", true), row("Hund ausgeführt?", true)], resolver: decisions)
        XCTAssertNil(obs["single"])
        XCTAssertNil(obs[JournalObservations.unknownKey(for: "Single?")])
        XCTAssertEqual(obs["outdoors"]?.answer, true)
    }

    // MARK: - Feelings

    func testImportedFeelingQuestionsMarkTheEndsOfTheScale() {
        let obs = build(imported: [row("Unter Stress gestanden?", false), row("Mich nervös oder ängstlich gefühlt?", true),
                                   row("Depressiv oder deprimiert gefühlt?", false)])
        XCTAssertEqual(obs["tension"]?.high, true)
        XCTAssertNil(obs["tension"]?.answer)
        XCTAssertNil(obs["tension"]?.scale, "a yes/no is never turned into a rating")
        XCTAssertEqual(obs["mood"]?.low, false)
    }

    func testARatingDecidesBothEnds() {
        let obs = build(imported: [row("Depressiv oder deprimiert gefühlt?", false)],
                        events: [event("mood", scale: 2, updated: 1), event("energy", scale: 5)])
        XCTAssertEqual(obs["mood"]?.scale, 2)
        XCTAssertEqual(obs["mood"]?.low, true)
        XCTAssertEqual(obs["mood"]?.high, false)
        XCTAssertEqual(obs["energy"]?.high, true)
    }

    // MARK: - Derived

    func testLateCaffeineFromTheLastCupBeforeSleep() {
        let onset = at(day, 23)
        let late = build(events: [event("caffeine", ts: at(day, 8), amount: 80), event("caffeine", ts: at(day, 16), amount: 80)],
                         onsets: [day: onset])
        XCTAssertEqual(late["caffeine_late"]?.answer, true)
        XCTAssertEqual(late["caffeine_late"]?.provenance, .derived)
        let early = build(events: [event("caffeine", ts: at(day, 8), amount: 80)], onsets: [day: onset])
        XCTAssertEqual(early["caffeine_late"]?.answer, false)
        let fallback = build(events: [event("caffeine", ts: at(day, 14.5), amount: 80)])
        XCTAssertEqual(fallback["caffeine_late"]?.answer, true, "without sleep, 14:00 is the line")
        let none = build(events: [event("caffeine", answer: false)])
        XCTAssertEqual(none["caffeine_late"]?.answer, false)
        let untimed = build(events: [event("caffeine", amount: 80)])
        XCTAssertNil(untimed["caffeine_late"], "a cup without a time cannot be late or early")
        let answered = build(imported: [row("Did you have caffeine late in the day?", false)],
                             events: [event("caffeine", ts: at(day, 20), amount: 80)], onsets: [day: onset])
        XCTAssertEqual(answered["caffeine_late"]?.answer, false, "an answer beats a derivation")
    }

    func testLateAlcoholFromTheLastDrinkWithinFourHoursOfSleep() {
        let onset = at(day, 23)
        let late = build(events: [event("alcohol", ts: at(day, 20), amount: 1, unit: "drinks")], onsets: [day: onset])
        XCTAssertEqual(late["alcohol_late"]?.answer, true)
        XCTAssertEqual(late["alcohol_late"]?.provenance, .derived)
        let early = build(events: [event("alcohol", ts: at(day, 18), amount: 1, unit: "drinks")], onsets: [day: onset])
        XCTAssertEqual(early["alcohol_late"]?.answer, false)
        let unknown = build(events: [event("alcohol", ts: at(day, 20), amount: 1, unit: "drinks")])
        XCTAssertNil(unknown["alcohol_late"], "without the night's onset nothing is late or early")
        let none = build(events: [event("alcohol", answer: false)])
        XCTAssertEqual(none["alcohol_late"]?.answer, false)
    }

    func testLongNapFromTwoHoursOn() {
        let long = build(events: [event("nap", ts: at(day, 14), amount: 130, unit: "minutes")])
        XCTAssertEqual(long["nap_long"]?.answer, true)
        let short = build(events: [event("nap", ts: at(day, 14), amount: 30, unit: "minutes")])
        XCTAssertEqual(short["nap_long"]?.answer, false)
        let unknown = build(events: [event("nap", ts: at(day, 14))])
        XCTAssertNil(unknown["nap_long"], "a nap without its minutes is neither")
    }

    func testLateMealFromFoodTimes() {
        let onset = at(day, 23)
        let late = build(events: [event("dinner", ts: at(day, 21), source: JournalEvent.Source.foodLog)], onsets: [day: onset])
        XCTAssertEqual(late["late_meal"]?.answer, true)
        let early = build(events: [event("dinner", ts: at(day, 18), source: JournalEvent.Source.foodLog)], onsets: [day: onset])
        XCTAssertEqual(early["late_meal"]?.answer, false)
        let unknown = build(events: [event("dinner", ts: at(day, 21), source: JournalEvent.Source.foodLog)])
        XCTAssertNil(unknown["late_meal"])
    }

    func testAlwaysRecordedThroughASourceMakesAnEmptyDayANo() {
        let all = JournalObservations.build(imported: [], native: [], events: [
            event("meditation", amount: 10, unit: "minutes", source: JournalEvent.Source.appleHealth, day: "2026-12-02"),
        ], resolver: resolver, autoMissingIsNo: ["meditation": "2026-12-02"], range: ("2026-12-01", "2026-12-04"))
        let meditation = all.filter { $0.behaviourId == "meditation" }
        XCTAssertEqual(meditation.map(\.day), ["2026-12-02", "2026-12-03", "2026-12-04"])
        XCTAssertEqual(meditation.map(\.answer), [true, false, false])
    }

    func testUsuallyNoOnAnAskedEntryCountsOnlyOnDaysTheJournalWasKept() {
        // shared_bed has no source: an empty day is a no only when the wearer answered something else that day.
        let all = JournalObservations.build(imported: [], native: [], events: [
            event("shared_bed", day: "2026-12-02"),
            event("alcohol", day: "2026-12-03"),
        ], resolver: resolver, autoMissingIsNo: ["shared_bed": "2026-12-01"], range: ("2026-12-01", "2026-12-04"))
        let bed = all.filter { $0.behaviourId == "shared_bed" }
        XCTAssertEqual(bed.map(\.day), ["2026-12-02", "2026-12-03"], "the 1st and 4th had no answer at all: unknown")
        XCTAssertEqual(bed.map(\.answer), [true, false])
    }

    // MARK: - Day attribution

    func testAfterMidnightBeforeSleepBelongsToTheEveningBefore() {
        let next = "2026-12-02"
        XCTAssertEqual(JournalObservations.day(forTimestamp: at(next, 0.5), mainSleepOnset: at(next, 1)), day)
        XCTAssertEqual(JournalObservations.day(forTimestamp: at(next, 1.5), mainSleepOnset: at(next, 1)), next)
        XCTAssertEqual(JournalObservations.day(forTimestamp: at(next, 3), mainSleepOnset: nil), day)
        XCTAssertEqual(JournalObservations.day(forTimestamp: at(next, 5), mainSleepOnset: nil), next)
        XCTAssertEqual(JournalObservations.day(forTimestamp: at(next, 0.5), mainSleepOnset: at(day, 23)), next,
                       "asleep before midnight: a coffee at 00:30 starts the new day")
    }

    // MARK: - Store

    func testReadFoldsBothStores() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertJournal([row("Koffein konsumiert?", true)], deviceId: "my-whoop")
        try await store.upsertJournalEvents([event("mood", scale: 4)])
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: ["my-whoop"])
        let obs = JournalObservations.byBehaviour(await JournalObservations.read(reader: reader, from: day, to: day), day: day)
        XCTAssertEqual(obs["caffeine"]?.answer, true)
        XCTAssertEqual(obs["mood"]?.scale, 4)
    }
}

final class JournalPrefillTests: XCTestCase {
    private let day = "2026-12-02"

    private func obs(_ id: String, _ answer: Bool?, _ provenance: JournalObservation.Provenance, day: String = "2026-12-01",
                     amount: Double? = nil, firstTs: Int? = nil, origin: JournalEvent.Origin? = nil, scale: Int? = nil)
        -> JournalObservation {
        JournalObservation(day: day, behaviourId: id, answer: answer, amount: amount, unit: amount == nil ? nil : "g",
                           firstTs: firstTs, scale: scale, provenance: provenance, prefillOrigin: origin)
    }

    func testFeelingsAreNeverSuggested() {
        let plan = JournalPrefill.plan(day: day, items: [.init(id: "mood")], today: [:],
                                       yesterday: ["mood": obs("mood", nil, .wearer, scale: 4)])
        XCTAssertTrue(plan.suggestions.isEmpty)
    }

    func testMeasuredBeforeYesterdayAndAnsweredStaysAnswered() {
        let midnight = Int(StoreReader.localDay(fromKey: "2026-12-01")!.timeIntervalSince1970)
        let items: [JournalPrefill.Item] = [.init(id: "caffeine"), .init(id: "creatine"), .init(id: "shared_bed")]
        let plan = JournalPrefill.plan(
            day: day, items: items,
            today: ["caffeine": obs("caffeine", true, .measured, day: day, amount: 95),
                    "shared_bed": obs("shared_bed", false, .wearer, day: day)],
            yesterday: ["caffeine": obs("caffeine", true, .wearer, amount: 80),
                        "creatine": obs("creatine", true, .wearer, amount: 5, firstTs: midnight + 8 * 3600)])
        XCTAssertEqual(plan.suggestions["caffeine"]?.basis, .measured)
        XCTAssertEqual(plan.suggestions["caffeine"]?.amount, 95)
        XCTAssertEqual(plan.suggestions["creatine"]?.basis, .yesterday)
        XCTAssertEqual(plan.suggestions["creatine"]?.amount, 5)
        XCTAssertEqual(plan.suggestions["creatine"]?.minuteOfDay, 8 * 60)
        XCTAssertEqual(plan.answered["shared_bed"]?.answer, false)
        XCTAssertNil(plan.suggestions["shared_bed"])
    }

    func testOnlyAGivenAnswerIsCarriedOverFromYesterday() {
        let plan = JournalPrefill.plan(day: day, items: [.init(id: "meditation")], today: [:],
                                       yesterday: ["meditation": obs("meditation", true, .measured)])
        XCTAssertNil(plan.suggestions["meditation"])
    }

    func testStillTrueAfterFourteenUnchangedDaysOnlyForDailyBehaviours() {
        let carried = Array(repeating: ["creatine": obs("creatine", true, .wearer, origin: .yesterday),
                                        "single": obs("single", true, .wearer, origin: .yesterday)], count: 14)
        let plan = JournalPrefill.plan(day: day, items: [.init(id: "creatine"), .init(id: "single")], today: [:],
                                       yesterday: carried[0], recent: carried)
        XCTAssertEqual(plan.askStillTrue, ["creatine"], "a mostly-same behaviour is expected not to change")
        var broken = carried
        broken[5]["creatine"] = obs("creatine", true, .wearer, origin: .edited)
        let again = JournalPrefill.plan(day: day, items: [.init(id: "creatine")], today: [:], yesterday: carried[0],
                                        recent: broken)
        XCTAssertTrue(again.askStillTrue.isEmpty)
    }

    func testNoUnlessISaySoSuggestsNoEvenAfterAYes() {
        let items: [JournalPrefill.Item] = [.init(id: "shared_bed", isFeeling: false, section: .daily, defaultNo: true),
                                            .init(id: "alcohol", isFeeling: false, section: .daily, defaultNo: true)]
        let plan = JournalPrefill.plan(
            day: day, items: items,
            today: ["alcohol": obs("alcohol", true, .measured, day: day, amount: 2)],
            yesterday: ["shared_bed": obs("shared_bed", true, .wearer)])
        XCTAssertEqual(plan.suggestions["shared_bed"]?.basis, .usual, "yesterday's yes is not carried over")
        XCTAssertEqual(plan.suggestions["shared_bed"]?.answer, false)
        XCTAssertEqual(plan.suggestions["alcohol"]?.basis, .measured, "measured data still wins")
        let answered = JournalPrefill.plan(day: day, items: items,
                                           today: ["shared_bed": obs("shared_bed", true, .wearer, day: day)], yesterday: [:])
        XCTAssertEqual(answered.answered["shared_bed"]?.answer, true)
        XCTAssertNil(answered.suggestions["shared_bed"])
    }

    func testBackfillReachesThreeDays() {
        XCTAssertTrue(JournalPrefill.canFillIn(day: "2026-12-07", today: "2026-12-07"))
        XCTAssertTrue(JournalPrefill.canFillIn(day: "2026-12-04", today: "2026-12-07"))
        XCTAssertFalse(JournalPrefill.canFillIn(day: "2026-12-03", today: "2026-12-07"))
        XCTAssertFalse(JournalPrefill.canFillIn(day: "2026-12-08", today: "2026-12-07"))
    }
}

final class JournalAnswersTests: XCTestCase {

    func testRowsUseBehaviourKeysAndFeelingEnds() {
        let obs = JournalObservations.build(
            imported: [JournalEntry(day: "2026-12-01", question: "Alkohol konsumiert?", answeredYes: true, notes: nil),
                       JournalEntry(day: "2026-12-01", question: "Unter Stress gestanden?", answeredYes: true, notes: nil),
                       JournalEntry(day: "2026-12-01", question: "Walked the dog?", answeredYes: false, notes: nil)],
            native: [], events: [], resolver: JournalWordingResolver(decisions: []))
        let rows = JournalAnswers.entries(obs)
        XCTAssertEqual(rows.map(\.question).sorted(), ["Walked the dog?", "alcohol", "tension.high"])
        XCTAssertEqual(rows.first { $0.question == "tension.high" }?.answeredYes, true)
    }

    func testStoredQuestionsResolveToTheSameKey() {
        let table = JournalWordingResolver(decisions: [])
        XCTAssertEqual(JournalAnswers.key(forStored: "Did you feel stressed?", resolver: table), "tension.high")
        XCTAssertEqual(JournalAnswers.key(forStored: "Magnesium eingenommen?", resolver: table), "magnesium")
        XCTAssertEqual(JournalAnswers.key(forStored: "magnesium", resolver: table), "magnesium")
        XCTAssertEqual(JournalAnswers.key(forStored: "mood.low", resolver: table), "mood.low")
        XCTAssertEqual(JournalAnswers.key(forStored: "Walked the dog?", resolver: table), "Walked the dog?")
        XCTAssertTrue(JournalAnswers.matches("magnesium", stored: "Did you take magnesium?"))
    }

    func testDisplayNames() {
        XCTAssertEqual(JournalAnswers.displayName("caffeine", languageTag: "de"), "Koffein")
        XCTAssertEqual(JournalAnswers.displayName("tension.high", languageTag: "de"), "Anspannung · Angespannt")
        XCTAssertEqual(JournalAnswers.displayName("Walked the dog?", languageTag: "de"), "Walked the dog?")
        let own = JournalBehaviourSetting(id: "custom.1", custom: true, nameOverride: "Gassi", updatedTs: 1)
        XCTAssertEqual(JournalAnswers.displayName("custom.1", languageTag: "de", settings: ["custom.1": own]), "Gassi")
    }
}
