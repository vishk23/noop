import XCTest
import WhoopStore
@testable import StrandAnalytics

final class ProgressTracksTests: XCTestCase {
    private let today = "2026-12-01"

    private func start(_ back: Int) -> Int {
        StrengthSession.daysBetween("1970-01-01", and: WeeklyDigestEngine.addDays(today, -back)) * 86_400 + 43_200
    }

    private func session(_ back: Int, avgHr: Int = 140, sport: String = "Running", modality: CardioModality = .foot,
                         distance: Double? = 10_000) -> CardioSessionMetrics {
        CardioSessionMetrics(startTs: start(back), endTs: start(back) + 3_000, day: WeeklyDigestEngine.addDays(today, -back),
                             sport: sport, source: "test", modality: modality, durationS: 3_000, distanceM: distance,
                             avgHr: avgHr, maxHr: nil, energyKcal: nil, strain: nil, steps: nil)
    }

    private func workout(_ back: Int, _ lifts: [(id: String, kg: Double?, reps: Int)]) -> HevyWorkout {
        HevyWorkout(id: "w\(back)", title: "W", routineId: nil, notes: nil, startTs: start(back), endTs: start(back) + 3_600, updatedAtTs: start(back), createdAtTs: start(back),
                    exercises: lifts.enumerated().map { index, lift in
                        HevyExercise(index: index, title: lift.id, templateId: lift.id, supersetId: nil, notes: nil,
                                     sets: [HevySet(index: 0, type: .normal, weightKg: lift.kg, reps: lift.reps,
                                                    distanceM: nil, durationS: nil, rpe: nil, customMetric: nil)])
                    })
    }

    private func template(_ id: String, type: String = "weight_reps") -> HevyExerciseTemplate {
        HevyExerciseTemplate(id: id, title: id, type: type, primaryMuscleGroup: .chest, secondaryMuscleGroups: [],
                             equipment: .barbell, isCustom: false)
    }

    private func build(_ workouts: [HevyWorkout] = [], _ sessions: [CardioSessionMetrics] = []) -> [ProgressTrack] {
        ProgressTracks.build(workouts: workouts, templates: ["BP": template("BP"), "PU": template("PU", type: "reps_only")],
                             sessions: sessions, through: today)
    }

    func testLiftDirectionsFollowTheLoad() {
        for (step, expected) in [(2.5, ProgressDirection.better), (-2.5, .worse)] {
            let workouts = (0..<6).map { workout(35 - $0 * 6, [("BP", 80 + Double($0) * step, 5)]) }
            let track = build(workouts)[0]
            XCTAssertEqual(track.direction, expected)
            XCTAssertEqual(track.measure, .oneRepMaxKg)
            XCTAssertEqual(track.points.count, 6)
        }
    }

    func testBodyweightCountsRepetitions() {
        let track = build((0..<6).map { workout(35 - $0 * 6, [("PU", nil, 6 + $0)]) })[0]
        XCTAssertEqual(track.measure, .repetitions)
        XCTAssertEqual(track.direction, .better)
        XCTAssertEqual(track.best?.value, 11)
    }

    func testFewerHeartbeatsAreBetterAndEachSportIsReadAlone() {
        let sessions = (0..<6).map { session(35 - $0 * 6, avgHr: 160 - $0 * 3) }
            + (0..<6).map { session(34 - $0 * 6, avgHr: 130 + $0 * 3, sport: "Cycling", modality: .cycling) }
        let tracks = build([], sessions)
        XCTAssertEqual(tracks.first { $0.id == "sport:running" }?.direction, .better)
        XCTAssertEqual(tracks.first { $0.id == "sport:cycling" }?.direction, .worse)
        XCTAssertEqual(tracks.first { $0.id == "sport:running" }?.best?.value, 145 * 5)
    }

    func testAnImpossibleChangeIsNoVerdict() {
        let sessions = (0..<6).map { session(35 - $0 * 6, distance: 2_000 + Double($0) * 4_000) }
        XCTAssertEqual(build([], sessions)[0].direction, .unclear)
    }

    func testTooFewSessionsAndSportsWithoutDistanceClaimNothing() {
        let tracks = build([], [session(3), session(9)] + (0..<6).map { session($0 * 5, sport: "Tennis", modality: .other, distance: nil) })
        XCTAssertEqual(tracks.first { $0.id == "sport:running" }?.direction, .tooFew)
        let tennis = tracks.first { $0.id == "sport:tennis" }
        XCTAssertEqual(tennis?.direction, ProgressDirection.none)
        XCTAssertEqual(tennis?.measure, .minutes)
    }

    func testLongUnusedTracksAreLeftOut() {
        XCTAssertTrue(build([workout(300, [("BP", 80, 5)])], [session(300)]).isEmpty)
    }

    func testDefaultsMixLiftsAndSportsAndTheChoiceWins() {
        let tracks = ProgressTracks.build(
            workouts: (0..<4).map { workout($0 * 5, ["A", "B", "C", "D"].map { ($0, 50, 5) }) },
            templates: Dictionary(uniqueKeysWithValues: ["A", "B", "C", "D"].map { ($0, template($0)) }),
            sessions: [session(2), session(4, sport: "Cycling", modality: .cycling)], through: today)
        let shown = ProgressTracks.shown(tracks, stored: [])
        XCTAssertEqual(shown.map(\.isLift), [true, false, true, false])
        XCTAssertEqual(ProgressTracks.shown(tracks, stored: ["sport:cycling", "gone", "lift:D"]).map(\.id),
                       ["sport:cycling", "lift:D"])
        XCTAssertEqual(ProgressTracks.shown(tracks, stored: ["gone"]).map(\.id), shown.map(\.id))
    }

    func testChoiceKeepsOneAndStopsAtTheLimit() {
        XCTAssertEqual(ProgressTracks.toggled("a", shown: ["a"]), ["a"])
        XCTAssertEqual(ProgressTracks.toggled("a", shown: ["a", "b"]), ["b"])
        XCTAssertEqual(ProgressTracks.toggled("e", shown: ["a", "b", "c", "d"]), ["a", "b", "c", "d"])
        XCTAssertEqual(ProgressTracks.toggled("e", shown: ["a"]), ["a", "e"])
    }
}
