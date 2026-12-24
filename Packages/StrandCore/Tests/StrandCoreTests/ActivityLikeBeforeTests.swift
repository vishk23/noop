import XCTest
import WhoopStore
import StrandAnalytics
@testable import StrandCore

/// `ActivityLikeBefore` on synthetic confirmed sessions: evening rides and morning strength sessions.
final class ActivityLikeBeforeTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let day0 = 1_767_225_600   // 2026-01-01 00:00 UTC

    private func session(day: Int, hour: Int, minutes: Int, bpm: Int, sport: String,
                         source: String = WorkoutSource.confirmedSuggestionSource) -> WorkoutRow {
        let start = day0 + day * 86_400 + hour * 3600
        return WorkoutRow(startTs: start, endTs: start + minutes * 60, sport: sport, source: source,
                          durationS: Double(minutes * 60), energyKcal: nil, avgHr: bpm, maxHr: nil, strain: nil,
                          distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
    }

    private var history: [WorkoutRow] {
        (0..<6).map { session(day: $0 * 3, hour: 18, minutes: 60 + $0, bpm: 132 + $0, sport: "Cycling") }
            + (0..<6).map { session(day: $0 * 3 + 1, hour: 7, minutes: 45 + $0, bpm: 104 + $0, sport: "Weightlifting") }
    }

    func testAnEveningSpanLikeTheRidesIsARide() throws {
        let start = day0 + 30 * 86_400 + 18 * 3600 + 600
        let hint = try XCTUnwrap(ActivityLikeBefore.hint(start: start, end: start + 62 * 60, avgBpm: 134,
                                                         history: history, calendar: calendar))
        XCTAssertEqual(hint.kind, .cycle)
        XCTAssertGreaterThanOrEqual(hint.agreeing, ActivityLikeBefore.minimumAgreeing)
        XCTAssertEqual(history.first { $0.startTs == hint.exampleStart }?.sport, "Cycling")
    }

    func testAMorningSpanLikeTheLiftsIsStrength() throws {
        let start = day0 + 30 * 86_400 + 7 * 3600
        let hint = try XCTUnwrap(ActivityLikeBefore.hint(start: start, end: start + 47 * 60, avgBpm: 106,
                                                         history: history, calendar: calendar))
        XCTAssertEqual(hint.kind, .strength)
    }

    func testNothingUnlikeAnyConfirmedSessionOrWithTooFewExamples() {
        let start = day0 + 30 * 86_400 + 13 * 3600
        XCTAssertNil(ActivityLikeBefore.hint(start: start, end: start + 180 * 60, avgBpm: 165, history: history,
                                             calendar: calendar))
        let few = Array(history.prefix(4))
        let evening = day0 + 30 * 86_400 + 18 * 3600
        XCTAssertNil(ActivityLikeBefore.hint(start: evening, end: evening + 62 * 60, avgBpm: 134, history: few,
                                             calendar: calendar))
    }

    func testHandLoggedSessionsAndOtherTeachNothing() {
        let manual = history.map {
            WorkoutRow(startTs: $0.startTs, endTs: $0.endTs, sport: $0.sport, source: "manual",
                       durationS: $0.durationS, energyKcal: nil, avgHr: $0.avgHr, maxHr: nil, strain: nil,
                       distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        }
        let evening = day0 + 30 * 86_400 + 18 * 3600
        XCTAssertNil(ActivityLikeBefore.hint(start: evening, end: evening + 62 * 60, avgBpm: 134, history: manual,
                                             calendar: calendar))
        let other = (0..<6).map { session(day: $0 * 3, hour: 18, minutes: 60 + $0, bpm: 132 + $0, sport: "Workout") }
        XCTAssertNil(ActivityLikeBefore.hint(start: evening, end: evening + 62 * 60, avgBpm: 134, history: other,
                                             calendar: calendar))
    }

    func testADetectorsOwnSavesTeachNothing() {
        let detected = history.map {
            WorkoutRow(startTs: $0.startTs, endTs: $0.endTs, sport: $0.sport, source: "my-whoop-noop",
                       durationS: $0.durationS, energyKcal: nil, avgHr: $0.avgHr, maxHr: nil, strain: nil,
                       distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        }
        let evening = day0 + 30 * 86_400 + 18 * 3600
        do {
            XCTAssertNil(ActivityLikeBefore.hint(start: evening, end: evening + 62 * 60, avgBpm: 134, history: detected,
                                                 calendar: calendar))
        }
    }

    // MARK: More cases

    func testLaterSessionsTeachNothingAboutAnEarlierSpan() {
        // The whole history lies after the span: a hint may only lean on what the wearer had confirmed by then.
        let start = day0 - 86_400 + 18 * 3600
        XCTAssertNil(ActivityLikeBefore.hint(start: start, end: start + 62 * 60, avgBpm: 134, history: history,
                                             calendar: calendar))
    }

    func testDisagreeingNeighboursGiveNoHint() {
        // Evening sessions alike in every figure, in turn rides, runs and lifts: no kind has three of five.
        let sports = ["Cycling", "Running", "Weightlifting"]
        let mixed = (0..<9).map { i in session(day: i * 2, hour: 18, minutes: 60, bpm: 132, sport: sports[i % 3]) }
        let start = day0 + 30 * 86_400 + 18 * 3600
        XCTAssertNil(ActivityLikeBefore.hint(start: start, end: start + 60 * 60, avgBpm: 132, history: mixed,
                                             calendar: calendar))
    }

    func testTheExampleIsTheClosestSessionOfThatKind() throws {
        var rows = history
        let closest = session(day: 25, hour: 18, minutes: 66, bpm: 138, sport: "Cycling")
        rows.append(closest)
        let start = day0 + 30 * 86_400 + 18 * 3600
        let hint = try XCTUnwrap(ActivityLikeBefore.hint(start: start, end: start + 66 * 60, avgBpm: 138, history: rows,
                                                         calendar: calendar))
        XCTAssertEqual(hint.exampleStart, closest.startTs)
        XCTAssertLessThanOrEqual(hint.neighbours, ActivityLikeBefore.neighbourCount)
    }

    func testASpanWithoutHeartRateStillFindsItsKindByLengthAndTime() throws {
        let start = day0 + 30 * 86_400 + 18 * 3600
        let hint = try XCTUnwrap(ActivityLikeBefore.hint(start: start, end: start + 62 * 60, avgBpm: nil, history: history,
                                                         calendar: calendar))
        XCTAssertEqual(hint.kind, .cycle)
    }

    // MARK: Through the suggestion resolver

    private func candidate(start: Int, minutes: Int, bpm: Int, track: String = "heartRate",
                           kinds: [String] = ["strength", "cycle", "other"]) -> ActivityCandidateRow {
        ActivityCandidateRow(deviceId: "my-whoop", track: track, startTs: start, endTs: start + minutes * 60,
                             ruleVersion: ActivityCandidates.ruleVersion, avgBpm: bpm, peakBpm: bpm + 20, load: 100,
                             cadence: nil, locomotionShare: nil, kinds: kinds)
    }

    func testAnOpenHeartRateSpanPutsTheLearnedKindFirst() throws {
        let start = day0 + 30 * 86_400 + 18 * 3600
        let rows = ActivitySuggestions.resolve(candidates: [candidate(start: start, minutes: 62, bpm: 134)], answers: [],
                                               workouts: [], settings: .init(level: .more), history: history)
        let s = try XCTUnwrap(rows.first)
        XCTAssertEqual(s.kinds, [.cycle, .strength, .other], "cycling moves to the front, the rest keep their order")
        XCTAssertEqual(s.likelyKind, .cycle)
        XCTAssertNotNil(s.likeBefore)
    }

    func testWithoutHistoryTheDetectorsOrderStands() throws {
        let start = day0 + 30 * 86_400 + 18 * 3600
        let s = try XCTUnwrap(ActivitySuggestions.resolve(candidates: [candidate(start: start, minutes: 62, bpm: 134)],
                                                          answers: [], workouts: [], settings: .init(level: .more)).first)
        XCTAssertEqual(s.kinds, [.strength, .cycle, .other])
        XCTAssertNil(s.likeBefore)
    }

    func testAWalkAndAnAnsweredSpanAreLeftAlone() throws {
        let start = day0 + 30 * 86_400 + 18 * 3600
        let walk = try XCTUnwrap(ActivitySuggestions.resolve(
            candidates: [candidate(start: start, minutes: 62, bpm: 134, track: "walk", kinds: ["walk"])],
            answers: [], workouts: [], settings: .init(level: .more), history: history).first)
        XCTAssertEqual(walk.kinds, [.walk])
        XCTAssertNil(walk.likeBefore)
        let logged = WorkoutRow(startTs: start, endTs: start + 62 * 60, sport: "Cycling", source: "manual",
                                durationS: nil, energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil,
                                zonesJSON: nil, notes: nil, steps: nil)
        let covered = try XCTUnwrap(ActivitySuggestions.resolve(
            candidates: [candidate(start: start, minutes: 62, bpm: 134)], answers: [], workouts: [logged],
            settings: .init(level: .more), history: history).first)
        XCTAssertEqual(covered.state, .logged)
        XCTAssertNil(covered.likeBefore, "a span already logged asks nothing, so it needs no hint")
    }
}
