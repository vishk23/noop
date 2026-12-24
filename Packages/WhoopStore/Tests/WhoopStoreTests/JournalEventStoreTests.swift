import GRDB
import XCTest
@testable import WhoopStore

/// The journal as entries (v98): events, behaviour settings, wording decisions and stacks.
final class JournalEventStoreTests: XCTestCase {

    private func event(_ behaviour: String, _ day: String, id: String = UUID().uuidString, ts: Int? = nil,
                       amount: Double? = nil, source: String = JournalEvent.Source.manual, external: String? = nil,
                       updated: Int = 100) -> JournalEvent {
        JournalEvent(id: id, behaviourId: behaviour, day: day, ts: ts, amount: amount, unit: amount == nil ? nil : "mg",
                     source: source, externalId: external, createdTs: 100, updatedTs: updated)
    }

    func testEventsRoundTripInDayAndTimeOrder() async throws {
        let store = try await WhoopStore.inMemory()
        var full = event("caffeine", "2026-12-01", id: "a", ts: 2_000, amount: 80)
        full.endTs = 2_100
        full.prefillOrigin = .yesterday
        full.note = "flat white"
        full.scale = nil
        try await store.upsertJournalEvents([event("mood", "2026-12-02", id: "c"), full,
                                             event("caffeine", "2026-12-01", id: "b", ts: 1_000, amount: 60)])
        let all = try await store.journalEvents(from: "2026-12-01", to: "2026-12-02")
        XCTAssertEqual(all.map(\.id), ["b", "a", "c"])
        XCTAssertEqual(all[1], full)
        let caffeine = try await store.journalEvents(from: "2026-12-01", to: "2026-12-01", behaviourId: "caffeine")
        XCTAssertEqual(caffeine.compactMap(\.amount), [60, 80])
    }

    func testAnExplicitNoAndAScaleAreStored() async throws {
        let store = try await WhoopStore.inMemory()
        var no = event("alcohol", "2026-12-01", id: "no")
        no.answer = false
        var mood = event("mood", "2026-12-01", id: "mood")
        mood.scale = 4
        try await store.upsertJournalEvents([no, mood])
        let read = try await store.journalEvents(from: "2026-12-01", to: "2026-12-01")
        XCTAssertEqual(read.first { $0.id == "no" }?.answer, false)
        XCTAssertEqual(read.first { $0.id == "mood" }?.scale, 4)
    }

    func testTheSameSourceSampleReadTwiceUpdatesInsteadOfDuplicating() async throws {
        let store = try await WhoopStore.inMemory()
        let src = JournalEvent.Source.appleHealth
        try await store.upsertJournalEvents([event("caffeine", "2026-12-01", id: "first", amount: 80, source: src,
                                                   external: "hk-1")])
        try await store.upsertJournalEvents([event("caffeine", "2026-12-01", id: "second", amount: 95, source: src,
                                                   external: "hk-1", updated: 200)])
        let read = try await store.journalEvents(from: "2026-12-01", to: "2026-12-01")
        XCTAssertEqual(read.count, 1)
        XCTAssertEqual(read[0].id, "first", "the stored row keeps its id")
        XCTAssertEqual(read[0].amount, 95)
        XCTAssertEqual(read[0].updatedTs, 200)
    }

    func testReplaceTouchesOnlyItsSourceAndRange() async throws {
        let store = try await WhoopStore.inMemory()
        let src = JournalEvent.Source.appleHealth
        try await store.upsertJournalEvents([
            event("caffeine", "2026-12-01", id: "old-in", source: src, external: "1"),
            event("caffeine", "2026-11-20", id: "old-out", source: src, external: "2"),
            event("caffeine", "2026-12-01", id: "mine"),
        ])
        try await store.replaceJournalEvents([event("caffeine", "2026-12-02", id: "new", source: src, external: "3")],
                                             source: src, from: "2026-11-25", to: "2026-12-07")
        let ids = Set(try await store.journalEvents(from: "2026-11-01", to: "2026-12-31").map(\.id))
        XCTAssertEqual(ids, ["old-out", "mine", "new"])
    }

    func testDeleteRemovesOnlyTheNamedEvent() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.upsertJournalEvents([event("zinc", "2026-12-01", id: "x"), event("zinc", "2026-12-01", id: "y")])
        try await store.deleteJournalEvents(ids: ["x"])
        let left = try await store.journalEvents(from: "2026-12-01", to: "2026-12-01").map(\.id)
        XCTAssertEqual(left, ["y"])
    }

    func testBehaviourSettingsRoundTrip() async throws {
        let store = try await WhoopStore.inMemory()
        let own = JournalBehaviourSetting(id: "custom.walk-dog", custom: true, nameOverride: "Hund ausgeführt",
                                          category: "life", capturesJSON: "4", unit: "minutes", askWhen: "evening",
                                          section: "daily", sortIndex: 1, coachPrivate: true, updatedTs: 5)
        let single = JournalBehaviourSetting(id: "single", section: "mostlySame", autoMissingIsNo: true, updatedTs: 6)
        try await store.upsertJournalBehaviourSettings([single, own])
        let read = try await store.journalBehaviourSettings()
        XCTAssertEqual(read, [own, single])
        var off = single
        off.active = false
        off.archived = true
        try await store.upsertJournalBehaviourSettings([off])
        let changed = try await store.journalBehaviourSettings()
        XCTAssertEqual(changed.last, off)
        XCTAssertNil(changed.last?.coachPrivate)
    }

    func testWordingDecisionsAndTheAdoptionNeverOverridesALaterDecision() async throws {
        let store = try await WhoopStore.inMemory()
        let mine = JournalWordingDecision(wordingNorm: "hund ausgeführt?", wording: "Hund ausgeführt?",
                                          behaviourId: "custom.walk-dog", origin: .user, decidedTs: 10)
        try await store.upsertJournalWordingDecisions([mine])
        let adopted = JournalWordingDecision(wordingNorm: "hund ausgeführt?", wording: "Hund ausgeführt?",
                                             behaviourId: "outdoors", origin: .adopted, decidedTs: 1)
        let ignored = JournalWordingDecision(wordingNorm: "test?", wording: "Test?", behaviourId: nil, origin: .adopted,
                                             decidedTs: 1)
        let written = try await store.insertMissingJournalWordingDecisions([adopted, ignored])
        XCTAssertEqual(written, 1)
        let read = try await store.journalWordingDecisions()
        XCTAssertEqual(read, [mine, ignored])
        try await store.deleteJournalWordingDecision(wordingNorm: "test?")
        let afterDelete = try await store.journalWordingDecisions()
        XCTAssertEqual(afterDelete, [mine])
    }

    func testStacksRoundTrip() async throws {
        let store = try await WhoopStore.inMemory()
        let morning = JournalStack(id: "m", name: "Morgen", items: [.init(behaviourId: "creatine", amount: 5, unit: "g"),
                                                                   .init(behaviourId: "vitamin_d")], updatedTs: 1)
        try await store.upsertJournalStack(morning)
        let read = try await store.journalStacks()
        XCTAssertEqual(read, [morning])
        try await store.deleteJournalStack(id: "m")
        let none = try await store.journalStacks()
        XCTAssertEqual(none, [])
    }

    func testAWriteToAReadOnlyStoreFails() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("whoop.sqlite").path
        _ = try await WhoopStore(path: path)
        let reader = try WhoopStore.readOnly(path: path)
        do {
            try await reader.upsertJournalEvents([event("zinc", "2026-12-01")])
            XCTFail("a read-only store must refuse the write")
        } catch {}
    }
}

final class BehaviourEffectStoreTests: XCTestCase {
    func testAReplaceSwapsTheWholeRun() async throws {
        let store = try await WhoopStore.inMemory()
        let a = BehaviourEffectRow(behaviourId: "alcohol", outcome: "recovery", kind: "occurrence", window: "90", lag: 1,
                                   nWith: 12, nWithout: 40, meanWith: 48, meanWithout: 61, delta: -13, adjustedDelta: -10,
                                   cohensD: -0.8, p: 0.001, q: 0.01, stage: "clear", shown: true, weekdayShare: 0.8,
                                   carriedShare: 0, daysToNextStage: nil, needsSide: nil, unchanged30: false,
                                   computedDay: "2026-12-07")
        try await store.replaceBehaviourEffects([a])
        let read = try await store.behaviourEffects(window: "90")
        XCTAssertEqual(read, [a])
        var b = a
        b.behaviourId = "caffeine"
        try await store.replaceBehaviourEffects([b])
        let replaced = try await store.behaviourEffects()
        XCTAssertEqual(replaced.map(\.behaviourId), ["caffeine"])
    }
}
