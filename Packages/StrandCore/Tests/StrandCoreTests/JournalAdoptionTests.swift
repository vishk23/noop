import XCTest
@testable import StrandCore
import WhoopStore

final class JournalAdoptionTests: XCTestCase {

    private func item(_ canonical: String, aliases: [String] = [], custom: Bool = false, hidden: Bool = false,
                      numeric: Bool = false, unit: String? = nil, name: String? = nil,
                      group: String = "other") -> JournalAdoption.LegacyCatalogItem {
        .init(canonical: canonical, displayName: name, isNumeric: numeric, numericUnit: unit, group: group,
              hidden: hidden, custom: custom, aliases: aliases)
    }

    func testCatalogueAliasesPointAtTheCatalogueBehaviour() {
        let plan = JournalAdoption.catalogPlan([
            item("Did you take magnesium?", aliases: ["Magnesium eingenommen?", "Mg genommen?"]),
            item("Single?", hidden: true),
        ], now: 1)
        // The table already knows "Magnesium eingenommen?"; only the wording it does not know needs a decision.
        XCTAssertEqual(plan.decisions.map(\.wording), ["Mg genommen?"])
        XCTAssertEqual(plan.decisions.first?.behaviourId, "magnesium")
        XCTAssertEqual(plan.settings.first { $0.id == "single" }?.active, false)
        XCTAssertEqual(plan.settings.first { $0.id == "magnesium" }?.active, true)
    }

    func testAnUnknownOwnQuestionBecomesAnOwnBehaviour() {
        let plan = JournalAdoption.catalogPlan([
            item("Hund ausgeführt?", aliases: ["Gassi gegangen?"], custom: true, name: "Gassi", group: "lifestyle"),
            item("Brushed teeth?"),
        ], now: 1)
        let id = JournalAdoption.customId(for: "Hund ausgeführt?")
        XCTAssertTrue(id.hasPrefix("custom."))
        XCTAssertEqual(id, JournalAdoption.customId(for: "hund  ausgeführt?\n"), "stable for the same wording")
        XCTAssertEqual(Set(plan.decisions.map(\.wording)), ["Hund ausgeführt?", "Gassi gegangen?"])
        XCTAssertTrue(plan.decisions.allSatisfy { $0.behaviourId == id })
        let own = plan.settings.first { $0.id == id }
        XCTAssertEqual(own?.custom, true)
        XCTAssertEqual(own?.nameOverride, "Gassi")
        XCTAssertEqual(own?.category, "life")
        XCTAssertNil(plan.settings.first { $0.nameOverride == "Brushed teeth?" }, "a plain unknown wording waits for the tidy-up")
    }

    func testFeelingAliasesKeepTheirEndOfTheScale() {
        let plan = JournalAdoption.catalogPlan([item("Did you feel stressed?", aliases: ["Gestresst?"])], now: 1)
        XCTAssertEqual(plan.decisions.first?.behaviourId, "tension")
        XCTAssertEqual(plan.decisions.first?.qualifier, "high")
    }

    func testCaffeineLogKeepsHealthSampleIds() {
        let at = Date(timeIntervalSince1970: 1_764_576_000) // 2025-12-01 08:00 UTC
        let events = JournalAdoption.caffeineEvents([
            .init(id: "a", at: at, mg: 80, externalId: nil),
            .init(id: "b", at: at, mg: nil, externalId: "HK-1"),
        ], now: 5)
        XCTAssertEqual(events[0].source, JournalEvent.Source.adopted)
        XCTAssertEqual(events[0].amount, 80)
        XCTAssertEqual(events[0].unit, "mg")
        XCTAssertEqual(events[1].source, JournalEvent.Source.appleHealth)
        XCTAssertEqual(events[1].externalId, "HK-1")
        XCTAssertNil(events[1].unit)
    }

    func testSeriesBecomeMoodAlcoholAndLateCaffeine() {
        let events = JournalAdoption.seriesEvents(
            mood: [MetricPoint(day: "2026-11-01", key: "mood", value: 2)],
            alcoholDoses: [MetricPoint(day: "2026-11-01", key: "dose_alcohol", value: 3),
                           MetricPoint(day: "2026-11-02", key: "dose_alcohol", value: 0)],
            caffeineDoses: [MetricPoint(day: "2026-11-01", key: "dose_caffeine", value: 3),
                            MetricPoint(day: "2026-11-02", key: "dose_caffeine", value: 1)], now: 1)
        let byKey = Dictionary(uniqueKeysWithValues: events.map { ($0.behaviourId + $0.day, $0) })
        XCTAssertEqual(byKey["mood2026-11-01"]?.scale, 2)
        XCTAssertEqual(byKey["alcohol2026-11-01"]?.amount, 3)
        XCTAssertEqual(byKey["alcohol2026-11-02"]?.answer, false)
        XCTAssertEqual(byKey["caffeine_late2026-11-01"]?.answer, true)
        XCTAssertEqual(byKey["caffeine_late2026-11-02"]?.answer, false)
        XCTAssertNil(byKey["caffeine2026-11-01"], "a time bucket is never turned into milligrams")
    }

    func testRunOnceKeepsOriginalsAndDoesNotOverwriteLaterEdits() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: ["my-whoop"])
        let now = Date()
        let today = StoreReader.localDayKey(now)
        _ = try await store.upsertJournal([JournalEntry(day: today, question: "Kreatin eingenommen?", answeredYes: true,
                                                        notes: nil)], deviceId: "my-whoop")
        _ = try await store.upsertMetricSeries([MetricPoint(day: today, key: "mood", value: 4)], deviceId: "noop-mood")

        let first = try await JournalAdoption.run(reader: reader, catalog: [item("Did you take magnesium?",
                                                                                 aliases: ["Mg?"])],
                                                  caffeine: [.init(id: "c1", at: now, mg: 60, externalId: nil)], now: now)
        XCTAssertFalse(first.skipped)
        XCTAssertEqual(first.events, 2)
        let settings = try await store.journalBehaviourSettings()
        XCTAssertEqual(Set(settings.map(\.id)), ["magnesium", "creatine", "mood", "caffeine"])

        var edited = try await store.journalEvents(from: today, to: today, behaviourId: "mood")[0]
        edited.scale = 1
        edited.updatedTs += 10
        try await store.upsertJournalEvents([edited])
        let second = try await JournalAdoption.run(reader: reader, catalog: [], caffeine: [], now: now)
        XCTAssertTrue(second.skipped)
        let mood = try await store.journalEvents(from: today, to: today, behaviourId: "mood")
        XCTAssertEqual(mood.map(\.scale), [1])
        let original = try await store.metricSeries(deviceId: "noop-mood", key: "mood", from: today, to: today)
        XCTAssertEqual(original.map(\.value), [4], "the old store stays as it was")
    }
}
