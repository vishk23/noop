import XCTest
import StrandAnalytics
@testable import StrandCore
import WhoopStore

final class JournalEffectsPassTests: XCTestCase {

    private func day(_ n: Int) -> String { WeeklyDigestEngine.addDays("2026-09-01", n) }

    private func metric(_ day: String, recovery: Double, strain: Double, sleep: Double, deep: Double) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: sleep, efficiency: nil, deepMin: deep, remMin: nil, lightMin: nil,
                    disturbances: nil, restingHr: nil, avgHrv: nil, recovery: recovery, strain: strain,
                    exerciseCount: nil, steps: nil)
    }

    /// The day convention: the drink is answered on D, its night ends on D + 1, the outcome keyed D + 1 and the
    /// onset keyed D; the evening's hours to sleep come from the night's onset; feelings become outcomes.
    func testInputFollowsTheJournalDayConvention() throws {
        let d = day(0)
        let onset = Int(StoreReader.localDay(fromKey: d)!.timeIntervalSince1970) + 23 * 3600
        let observations = [
            JournalObservation(day: d, behaviourId: "alcohol", answer: true, amount: 2, unit: "drinks", count: 2,
                               lastTs: onset - 2 * 3600, provenance: .wearer),
            JournalObservation(day: d, behaviourId: "mood", answer: nil, scale: 2, low: true, high: false,
                               provenance: .wearer),
            JournalObservation(day: d, behaviourId: "sick", answer: true, provenance: .wearer, prefillOrigin: .yesterday),
        ]
        let input = JournalEffectsPass.makeInput(
            observations: observations,
            dailyRows: [metric(day(1), recovery: 40, strain: 12, sleep: 400, deep: 80)],
            onsets: [d: onset], outcomes: ["recovery": [day(1): 40]])
        XCTAssertEqual(input.answers["alcohol"]?[d], true)
        XCTAssertEqual(input.amounts["alcohol"]?[d], 2)
        XCTAssertEqual(input.hoursBeforeSleep["alcohol"]?[d] ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(input.lateHours["alcohol"], JournalBehaviourCatalog.lateAlcoholHoursBeforeSleep, "the Sleep Hygiene Index window for alcohol")
        XCTAssertEqual(input.outcomes["mood"]?[d], 2)
        XCTAssertEqual(input.outcomes["deep_share"]?[day(1)] ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(input.strainByDay[day(1)], 12)
        XCTAssertTrue(input.feelingKeys.contains("mood.low"))
        XCTAssertEqual(input.answers["mood.low"]?[d], true)
        XCTAssertEqual(input.excludedDays, [d, day(1)], "a sick day and the day after it")
        XCTAssertEqual(input.carried["sick"], [d])
        XCTAssertEqual(input.priors["alcohol"]?["recovery"], -5)
    }

    /// The pass stores rows from the store's own answers and scores, skips a second run with nothing new, and
    /// writes again when forced.
    func testRunStoresRowsAndSkipsWhenNothingChanged() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        var metrics: [DailyMetric] = []
        var events: [JournalEvent] = []
        for i in 0..<60 {
            let drank = i % 3 == 0
            events.append(JournalEvent(behaviourId: "alcohol", day: day(i), answer: drank, createdTs: 1, updatedTs: 1))
            let drankBefore = i > 0 && (i - 1) % 3 == 0
            metrics.append(metric(day(i), recovery: 60 + Double((i * 37) % 11) - 5 - (drankBefore ? 12 : 0),
                                  strain: 10 + Double(i % 4), sleep: 420 + Double(i % 7) * 5, deep: 80))
        }
        _ = try await store.upsertDailyMetrics(metrics, deviceId: "my-whoop-noop")
        try await store.upsertJournalEvents(events)

        let now = StoreReader.localDay(fromKey: day(60))!.addingTimeInterval(12 * 3600)
        let wrote = await JournalEffectsPass.run(reader: reader, now: now)
        XCTAssertTrue(wrote)
        let rows = try await store.behaviourEffects(window: "all")
        let recovery = try XCTUnwrap(rows.first { $0.behaviourId == "alcohol" && $0.outcome == "recovery" && $0.kind == "occurrence" })
        XCTAssertEqual(recovery.lag, 1)
        XCTAssertEqual(recovery.delta ?? 0, -12, accuracy: 2)
        let recent = try await store.behaviourEffects(window: "90")
        XCTAssertFalse(recent.isEmpty)

        let again = await JournalEffectsPass.run(reader: reader, now: now)
        XCTAssertFalse(again, "nothing changed since the last run")
        let forced = await JournalEffectsPass.run(reader: reader, now: now, force: true)
        XCTAssertTrue(forced)
    }
}
