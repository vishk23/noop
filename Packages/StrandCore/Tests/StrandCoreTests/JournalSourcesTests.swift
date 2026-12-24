import XCTest
@testable import StrandCore
import WhoopStore

final class JournalSourcesTests: XCTestCase {

    private func ts(_ day: String, _ hour: Double) -> Int {
        Int(StoreReader.localDay(fromKey: day)!.timeIntervalSince1970) + Int(hour * 3600)
    }

    private func food(_ id: String, at: Int, totals: FoodNutrientValues, meal: String? = nil) -> FoodLogEntry {
        FoodLogEntry(id: id, loggedAt: at, day: StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(at))),
                     meal: meal, foodId: nil, name: id, grams: 100, per100g: nil, totals: totals, origin: .quick,
                     createdAt: at, updatedAt: at)
    }

    func testFoodLogGivesMealsDrinksAndCaffeineOnTheJournalDay() {
        let d = "2026-12-05"
        let onsets = [d: ts(d, 24.5)]   // asleep at 00:30
        let entries = [
            food("oats", at: ts(d, 7.5), totals: ["energy_kcal": 350]),
            food("coffee", at: ts(d, 8), totals: ["caffeine_mg": 80]),
            food("wine", at: ts(d, 20), totals: ["alcohol_g": 28], meal: "dinner"),
            food("late espresso", at: ts(d, 24.25), totals: ["caffeine_mg": 60]),
        ]
        let events = JournalSources.foodEvents(entries, onsets: onsets, now: 1)
        XCTAssertEqual(Set(events.map(\.behaviourId)), ["breakfast", "dinner", "snacks", "caffeine", "alcohol"])
        let alcohol = events.first { $0.behaviourId == "alcohol" }
        XCTAssertEqual(alcohol?.amount ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(alcohol?.unit, "drinks")
        let caffeine = events.filter { $0.behaviourId == "caffeine" }
        XCTAssertEqual(caffeine.map(\.day), [d, d], "the espresso after midnight before bed is the evening's")
        XCTAssertTrue(events.allSatisfy { $0.source == JournalEvent.Source.foodLog && $0.prefillOrigin == .data })
        XCTAssertEqual(Set(events.map(\.id)).count, events.count)
    }

    func testWorkoutsAndNaps() {
        let d = "2026-12-05"
        let rows = [
            WorkoutRow(startTs: ts(d, 18), endTs: ts(d, 18.5), sport: "Sauna", source: "whoop", durationS: 1_200,
                       energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil),
            WorkoutRow(startTs: ts(d, 7), endTs: ts(d, 7.5), sport: "Yoga", source: "apple-health", durationS: nil,
                       energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil),
            WorkoutRow(startTs: ts(d, 9), endTs: ts(d, 10), sport: "Running", source: "whoop", durationS: nil,
                       energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil),
        ]
        let w = JournalSources.workoutEvents(rows, onsets: [:], now: 1)
        XCTAssertEqual(w.map(\.behaviourId).sorted(), ["sauna", "stretching"])
        XCTAssertEqual(w.first { $0.behaviourId == "sauna" }?.amount, 20)
        XCTAssertEqual(w.first { $0.behaviourId == "stretching" }?.amount, 30)

        func row(_ sport: String, _ from: Double, _ to: Double) -> WorkoutRow {
            WorkoutRow(startTs: ts(d, from), endTs: ts(d, to), sport: sport, source: "whoop", durationS: nil, energyKcal: nil,
                       avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        }
        let onsets = [d: ts(d, 23)]
        let evening = JournalSources.workoutEvents([row("Traditional Strength Training", 21.5, 22.5), row("Sauna", 22, 22.5),
                                                    row("Breathwork", 22.6, 22.7), row("Running", 18, 19)],
                                                   onsets: onsets, now: 1)
        XCTAssertEqual(evening.map(\.behaviourId).sorted(), ["breathing", "late_workout", "sauna", "strength_training"],
                       "only the strength session ends within an hour of sleep and loads the body")
        XCTAssertEqual(evening.first { $0.behaviourId == "late_workout" }?.day, d)

        let night = CachedSleepSession(startTs: ts("2026-12-04", 23), endTs: ts(d, 7), efficiency: nil, restingHr: nil,
                                       avgHrv: nil, stagesJSON: nil)
        let nap = CachedSleepSession(startTs: ts(d, 14), endTs: ts(d, 14.5), efficiency: nil, restingHr: nil,
                                     avgHrv: nil, stagesJSON: nil)
        let blip = CachedSleepSession(startTs: ts(d, 16), endTs: ts(d, 16.1), efficiency: nil, restingHr: nil,
                                      avgHrv: nil, stagesJSON: nil)
        let naps = JournalSources.napEvents([night, nap, blip], onsets: [:], now: 1)
        XCTAssertEqual(naps.map(\.behaviourId), ["nap"])
        XCTAssertEqual(naps.first?.amount, 30)
    }

    func testMenstrualFlowMarksAPeriodDay() {
        let d = "2026-12-05"
        let events = JournalSources.healthEvents([.init(kind: "menstrual", id: "m1", start: ts(d, 8))],
                                                 source: JournalEvent.Source.appleHealth, onsets: [:], wakeByDay: [:], now: 1)
        XCTAssertEqual(events.map(\.behaviourId), ["period"])
        XCTAssertEqual(events.first?.day, d)
    }

    func testHealthSamplesIncludingMorningLight() {
        let d = "2026-12-05"
        let samples = [
            JournalSources.HealthSample(kind: "caffeine", id: "c", start: ts(d, 9), value: 95),
            JournalSources.HealthSample(kind: "alcohol", id: "a", start: ts(d, 21), value: 1),
            JournalSources.HealthSample(kind: "mindful", id: "m", start: ts(d, 12), end: ts(d, 12.25)),
            JournalSources.HealthSample(kind: "daylight", id: "l1", start: ts(d, 7.5), end: ts(d, 8)),
            JournalSources.HealthSample(kind: "daylight", id: "l2", start: ts(d, 15), end: ts(d, 16)),
            JournalSources.HealthSample(kind: "sexual", id: "s", start: ts(d, 23)),
        ]
        let events = JournalSources.healthEvents(samples, source: JournalEvent.Source.appleHealth, onsets: [:],
                                                 wakeByDay: [d: ts(d, 7)], now: 1)
        XCTAssertEqual(events.map(\.behaviourId).sorted(),
                       ["alcohol", "caffeine", "meditation", "morning_light", "outdoors", "outdoors", "sexual_activity"])
        XCTAssertEqual(events.first { $0.behaviourId == "meditation" }?.amount, 15)
    }

    func testAFailedHealthReadDeletesNothing() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: [])
        let d = "2026-12-05"
        try await JournalSources.storeHealth(reader: reader,
                                             samples: [.init(kind: "caffeine", id: "c", start: ts(d, 9), value: 95)],
                                             source: JournalEvent.Source.appleHealth, from: d, to: d)
        try await JournalSources.storeHealth(reader: reader, samples: nil, source: JournalEvent.Source.appleHealth,
                                             from: d, to: d)
        var stored = try await store.journalEvents(from: d, to: d)
        XCTAssertEqual(stored.count, 1)
        try await JournalSources.storeHealth(reader: reader, samples: [], source: JournalEvent.Source.appleHealth,
                                             from: d, to: d)
        stored = try await store.journalEvents(from: d, to: d)
        XCTAssertTrue(stored.isEmpty, "an empty read is a real answer: the sample was deleted at the source")
    }
}
