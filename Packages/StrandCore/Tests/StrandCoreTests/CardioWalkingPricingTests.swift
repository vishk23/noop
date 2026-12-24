import XCTest
import StrandAnalytics
import WhoopProtocol
import WhoopStore
@testable import StrandCore

/// Training Load plan §9.7 Q69 (AI-40): a walk's cardio load counts only its minutes whose mean heart rate reaches
/// 40 % of the heart-rate reserve, judged minute by minute as the WHO minutes are, with no edge for the whole session;
/// other sports are priced as before.
final class CardioWalkingPricingTests: XCTestCase {
    private let maxHR = 180.0, resting = 60.0    // reserve 120: 40 % sits at 108 bpm

    /// `minutes` of samples every two seconds at `bpm` from `start`.
    private func trace(from start: Int, minutes: Int, bpm: Int) -> [HRSample] {
        stride(from: start, to: start + minutes * 60, by: 2).map { HRSample(ts: $0, bpm: bpm) }
    }

    /// `minutes` whole minutes from `start` (a minute boundary) whose readings alternate between `low` and `high`.
    private func alternating(from start: Int, minutes: Int, low: Int, high: Int) -> [HRSample] {
        stride(from: start, to: start + minutes * 60, by: 2).map { HRSample(ts: $0, bpm: ($0 / 2) % 2 == 0 ? low : high) }
    }

    private func load(_ samples: [HRSample], start: Int, end: Int, sport: String) -> TrainingCardioLoad? {
        let gate = CardioLoadPricing.isWalking(sport: sport) ? CardioLoadPricing.WalkingGate(restingHR: resting) : nil
        return CardioLoadPricing.makeCardioLoad(sessionId: "s", samples: samples, start: start, end: end,
                                                source: .noopBand, maxHR: maxHR, restingHR: resting, sex: "male",
                                                walkingGate: gate)
    }

    /// Q12 of the review: walking is read from stable sport keys, never from parts of German words, so the German
    /// "Laufband gehen" (a treadmill walk) stays a walk although it holds "lauf".
    func testWhichSportsAreWalking() {
        for sport in ["Walking", "Hiking", "Treadmill walk", "Nordic walking", "outdoor_walk", "Spazieren",
                      "Wandern", "Laufband gehen", "Rucking"] {
            XCTAssertTrue(CardioLoadPricing.isWalking(sport: sport), sport)
        }
        for sport in ["Running", "Treadmill run", "Trail running", "Laufen", "Cycling", "Swimming", "Strength"] {
            XCTAssertFalse(CardioLoadPricing.isWalking(sport: sport), sport)
        }
    }

    func testAWalkCountsOnlyItsModerateMinutes() throws {
        let start = 1_800_000_000
        let slow = trace(from: start, minutes: 15, bpm: 96)            // 30 % of the reserve: light movement
        let brisk = trace(from: start + 15 * 60, minutes: 15, bpm: 132) // 60 %: moderate and up
        let end = start + 30 * 60
        let walk = try XCTUnwrap(load(slow + brisk, start: start, end: end, sport: "Walking"))
        let run = try XCTUnwrap(load(slow + brisk, start: start, end: end, sport: "Running"))
        let briskOnly = try XCTUnwrap(load(trace(from: start, minutes: 15, bpm: 96).map { HRSample(ts: $0.ts, bpm: 0) }
                                           + brisk, start: start, end: end, sport: "Running"))
        XCTAssertLessThan(walk.trimp, run.trimp, "the slow half carries no load on a walk")
        XCTAssertEqual(walk.trimp, briskOnly.trimp, accuracy: 1e-6, "and the brisk half counts in full")
        XCTAssertGreaterThan(walk.trimp, 0)
    }

    /// The gate is per minute, by the minute's mean: a minute averaging moderate counts whole, its readings below the
    /// edge included; a minute averaging below counts nothing, its readings above the edge included. The same minutes
    /// the WHO minutes count (`ActiveMinutes.day`).
    func testTheGateReadsEachMinutesMean() throws {
        let start = 1_800_000_000 - 1_800_000_000 % 60
        let end = start + 15 * 60
        // 100 and 140 bpm alternate: mean 120, 50 % of the reserve, though half the readings sit at 33 %.
        let above = alternating(from: start, minutes: 15, low: 100, high: 140)
        let walkAbove = try XCTUnwrap(load(above, start: start, end: end, sport: "Walking"))
        let runAbove = try XCTUnwrap(load(above, start: start, end: end, sport: "Running"))
        XCTAssertEqual(walkAbove.trimp, runAbove.trimp, accuracy: 1e-6, "every reading of a moderate minute counts")
        // 80 and 120 bpm alternate: mean 100, 33 %, though half the readings sit at 50 %.
        let below = alternating(from: start, minutes: 15, low: 80, high: 120)
        let walkBelow = try XCTUnwrap(load(below, start: start, end: end, sport: "Walking"))
        XCTAssertEqual(walkBelow.trimp, 0, "no reading of a light minute counts")
        let who = ActiveMinutes.day(hr: above, steps: [], sessions: [start..<end], restingHR: resting, maxHR: maxHR)
        XCTAssertEqual(who.sessionModerate + who.sessionVigorous, 15)
        XCTAssertEqual(ActiveMinutes.moderateMinutes(above, restingHR: resting, maxHR: maxHR).count, 15)
        XCTAssertEqual(ActiveMinutes.day(hr: below, steps: [], sessions: [start..<end], restingHR: resting,
                                         maxHR: maxHR).equivalentMinutes, 0)
    }

    /// A minute with too few readings is not read, for load as for the WHO minutes.
    func testASparseMinuteIsNotRead() {
        let start = 1_800_000_000 - 1_800_000_000 % 60
        let sparse = stride(from: start, to: start + 60, by: 10).map { HRSample(ts: $0, bpm: 140) } // 6 readings
        XCTAssertTrue(ActiveMinutes.moderateMinutes(sparse, restingHR: resting, maxHR: maxHR).isEmpty)
        XCTAssertEqual(ActiveMinutes.moderateMinutes(sparse, restingHR: resting, maxHR: maxHR, minimumSamples: 1).count, 1)
    }

    /// A stroll entirely below the edge is a measured session with no load, never an unpriced one: an unpriced
    /// session would leave its day as unknown and blank the comparison.
    func testAStrollIsMeasuredWithNoLoad() throws {
        let start = 1_800_000_000
        let stroll = try XCTUnwrap(load(trace(from: start, minutes: 30, bpm: 96), start: start, end: start + 1_800,
                                        sport: "Walking"))
        XCTAssertEqual(stroll.trimp, 0)
        XCTAssertEqual(stroll.source, .noopBand)
        XCTAssertGreaterThan(stroll.coveredMinutes, 20)
    }

    /// No edge for the whole session: one more minute above the edge adds a minute's load, never the whole walk.
    func testNoCliffPerSession() throws {
        let start = 1_800_000_000 - 1_800_000_000 % 60
        let below = try XCTUnwrap(load(trace(from: start, minutes: 30, bpm: 107), start: start, end: start + 1_800,
                                       sport: "Walking"))
        let above = try XCTUnwrap(load(trace(from: start, minutes: 30, bpm: 108), start: start, end: start + 1_800,
                                       sport: "Walking"))
        XCTAssertEqual(below.trimp, 0)
        let mixed = trace(from: start, minutes: 29, bpm: 107) + trace(from: start + 29 * 60, minutes: 1, bpm: 108)
        let one = try XCTUnwrap(load(mixed, start: start, end: start + 1_800, sport: "Walking"))
        XCTAssertGreaterThan(one.trimp, 0)
        XCTAssertLessThan(one.trimp, above.trimp / 10, "a minute over the edge adds a minute's load")
    }

    /// A walk without a trace, estimated from its average heart rate, follows the walking rule too: no load below
    /// the edge, an estimate (never a measured load) above it. A run is estimated as before.
    func testTheAverageEstimateFollowsTheWalkingRule() throws {
        func session(_ sport: String, avg: Int) -> UnifiedTrainingSession {
            let row = WorkoutRow(startTs: 0, endTs: 1_800, sport: sport, source: "manual", durationS: 1_800,
                                 energyKcal: nil, avgHr: avg, maxHr: nil, strain: nil, distanceM: nil,
                                 zonesJSON: nil, notes: nil, steps: nil)
            return UnifiedTrainingSession(id: sport, kind: .endurance, row: row, components: [],
                                          fusionOrigin: "automatic")
        }
        let gate = CardioLoadPricing.WalkingGate(restingHR: resting)
        let stroll = try XCTUnwrap(CardioLoadPricing.averageHeartRateLoad(
            for: session("Walking", avg: 100), maxHR: maxHR, restingHR: resting, sex: "male", walkingGate: gate))
        XCTAssertEqual(stroll.trimp, 0)
        XCTAssertEqual(stroll.source, .averageHeartRate)
        let brisk = try XCTUnwrap(CardioLoadPricing.averageHeartRateLoad(
            for: session("Walking", avg: 125), maxHR: maxHR, restingHR: resting, sex: "male", walkingGate: gate))
        XCTAssertGreaterThan(brisk.trimp, 0)
        var resolution = TrainingCardioLoadResolution()
        resolution.record(brisk)
        XCTAssertNotNil(resolution.estimates["Walking"], "an estimate is kept with the estimates")
        XCTAssertNil(resolution.loads["Walking"])
        let run = try XCTUnwrap(CardioLoadPricing.averageHeartRateLoad(
            for: session("Running", avg: 100), maxHR: maxHR, restingHR: resting, sex: "male"))
        XCTAssertGreaterThan(run.trimp, 0)
    }

    /// The ledger version moved with the rule, so a row priced under the old rule is never read as current.
    func testLedgerMethodVersionMarksTheRule() {
        XCTAssertEqual(CardioLoadPricing.cardioLoadMethod, "banister-hrr")
        XCTAssertEqual(CardioLoadPricing.cardiovascularLoadRecipeVersion, 3)
    }

    /// A session whose raw heart rate is gone keeps its version-2 load through the AI-40 rebuild, a walk as well as
    /// any other sport, and the kept load is carried into version 3 so the next ordinary pass reads it too.
    func testAVersionTwoRowWithoutATraceSurvivesTheRebuild() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "strap", registeredWhoopIds: ["strap"])
        var sessions: [UnifiedTrainingSession] = []
        var rows: [TrainingSessionLoadRow] = []
        for (index, sport) in ["Walking", "Cycling"].enumerated() {
            let start = 1_700_000_000 + index * 86_400
            let row = WorkoutRow(startTs: start, endTs: start + 3_600, sport: sport, source: "manual",
                                 durationS: 3_600, energyKcal: nil, avgHr: 110, maxHr: nil, strain: nil,
                                 distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
            let session = UnifiedTrainingSession(id: sport, kind: .endurance, row: row, components: [],
                                                 fusionOrigin: "automatic")
            sessions.append(session)
            rows.append(TrainingSessionLoadRow(
                sessionId: sport, method: CardioLoadPricing.cardioLoadMethod, methodVersion: 2, startTs: start,
                endTs: start + 3_600, trimp: 42.5 + Double(index), effort: 9, hrSource: "noop_band",
                coveredMinutes: 58, possibleMinutes: 60, hrmaxUsed: maxHR, restingHrUsed: resting,
                inputFingerprint: CardioLoadPricing.cardioLoadFingerprint(session: session),
                computedAtTs: start + 30 * 86_400))
        }
        try await store.upsertTrainingSessionLoads(rows)

        for recompute in [true, false] {
            let result = await CardioLoadPricing.price(sessions, reader: reader, maxHR: maxHR, sex: "male",
                                                       dataRevision: 0, cache: CardioLoadCache(), budget: 300,
                                                       recompute: recompute)
            XCTAssertEqual(result.resolution.loads["Walking"]?.trimp, 42.5, "recompute \(recompute)")
            XCTAssertEqual(result.resolution.loads["Cycling"]?.trimp, 43.5, "recompute \(recompute)")
            XCTAssertEqual(result.resolution.loads["Walking"]?.source, .noopBand)
            XCTAssertTrue(result.resolution.estimates.isEmpty, "no measured load is replaced by an estimate")
        }
        let carried = try await store.trainingSessionLoads(sessionIds: ["Walking", "Cycling"],
                                                           method: CardioLoadPricing.cardioLoadMethod, methodVersion: 3)
        XCTAssertEqual(carried["Walking"]?.trimp, 42.5)
        XCTAssertEqual(carried["Cycling"]?.trimp, 43.5)
        let old = try await store.trainingSessionLoads(sessionIds: ["Walking"],
                                                       method: CardioLoadPricing.cardioLoadMethod, methodVersion: 2)
        XCTAssertEqual(old["Walking"]?.trimp, 42.5, "the earlier row stays where it was")
    }
}
