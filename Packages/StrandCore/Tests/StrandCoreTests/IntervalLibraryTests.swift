import XCTest
@testable import StrandCore
import StrandAnalytics
import StrandTraining
import WhoopStore

/// Interval templates: the built-ins, the wearer's own in the store, a pulse phase, "Longer", the countdown and laps.
final class IntervalLibraryTests: XCTestCase {

    private func store() async throws -> WhoopStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try await WhoopStore(path: dir.appendingPathComponent("s.sqlite").path)
    }

    func testTheSixBuiltInsAreValidWithWarmUpAndCoolDown() {
        XCTAssertEqual(IntervalTemplate.builtIns.count, 6)
        for t in IntervalTemplate.builtIns {
            XCTAssertTrue(t.isValid, t.name)
            XCTAssertEqual(t.phases.first?.kind, .warmup, t.name)
            XCTAssertEqual(t.phases.last?.kind, .cooldown, t.name)
        }
        let fourByFour = IntervalTemplate.builtIn(.fourByFour)
        // Warm-up, four work, three recoveries (none after the last), cool-down.
        XCTAssertEqual(fourByFour.phases.count, 9)
        XCTAssertEqual(fourByFour.workCount, 4)
        XCTAssertEqual(fourByFour.plannedSeconds, 2_400)
        XCTAssertTrue(IntervalTemplate.builtIn(.eightBy400).requiresGPS)
        XCTAssertNil(IntervalTemplate.builtIn(.eightBy400).plannedSeconds)
        XCTAssertEqual(IntervalTemplate.builtIn(.pyramid).workCount, 5)
        // Every copied phase has its own identity, so the guidance stays valid.
        let ids = fourByFour.phases.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(WorkoutGuidance(phases: fourByFour.phases).isValid)
    }

    func testIntervalsAreOfferedForEnduranceAndHIITOnly() {
        XCTAssertTrue(IntervalTemplate.offered(forSport: "Running"))
        XCTAssertTrue(IntervalTemplate.offered(forSport: "Cycling"))
        XCTAssertTrue(IntervalTemplate.offered(forSport: "HIIT"))
        XCTAssertTrue(IntervalTemplate.offered(forSport: "Rowing"))
        XCTAssertFalse(IntervalTemplate.offered(forSport: "Strength Training"))
        XCTAssertFalse(IntervalTemplate.offered(forSport: "Yoga"))
        XCTAssertFalse(IntervalTemplate.offered(forSport: "Mobility"))
    }

    func testOwnTemplatesAreStoredListedAndDeleted() async throws {
        let store = try await store()
        var mine = IntervalTemplate.blank(name: "Hills")
        let saved = await IntervalLibrary.save(mine, store: store)
        XCTAssertTrue(saved)
        // A built-in is never stored.
        let builtInSaved = await IntervalLibrary.save(IntervalTemplate.builtIn(.tabata), store: store)
        XCTAssertFalse(builtInSaved)
        var all = await IntervalLibrary.all(store: store)
        XCTAssertEqual(all.count, 7)
        XCTAssertEqual(all.last?.name, "Hills")
        mine.blocks[0].repeats = 8
        let resaved = await IntervalLibrary.save(mine, store: store)
        XCTAssertTrue(resaved)
        let reread = await IntervalLibrary.template(id: mine.id, store: store)
        XCTAssertEqual(reread?.workCount, 8)
        await IntervalLibrary.delete(id: mine.id, store: store)
        all = await IntervalLibrary.all(store: store)
        XCTAssertEqual(all.count, 6)
    }

    func testAPulsePhaseEndsAtItsPulseOrItsLongestTime() {
        var g = WorkoutGuidance(phases: [
            .init(kind: .work, seconds: 60),
            .init(kind: .recovery, seconds: 180, untilBpm: 120),
            .init(kind: .work, seconds: 60),
        ])
        g.update(seconds: 60, meters: 0, distanceFresh: false, paused: false, heartRate: 170)
        XCTAssertEqual(g.index, 1)
        // A pulse that is already low does not end it in its first seconds.
        g.update(seconds: 65, meters: 0, distanceFresh: false, paused: false, heartRate: 110)
        XCTAssertEqual(g.index, 1)
        g.update(seconds: 90, meters: 0, distanceFresh: false, paused: false, heartRate: 140)
        XCTAssertEqual(g.index, 1)
        g.update(seconds: 100, meters: 0, distanceFresh: false, paused: false, heartRate: 118)
        XCTAssertEqual(g.index, 2)
        // Without readings the next pulse phase would run to its cap; here it is a timed work phase.
        XCTAssertEqual(g.remaining(seconds: 100, meters: 0), 60)
    }

    func testLongerAddsThirtySecondsAndTheCountdownCountsThree() {
        var g = WorkoutGuidance(phases: [.init(kind: .work, seconds: 60), .init(kind: .recovery, seconds: 60)])
        XCTAssertNil(g.countdown(seconds: 50, meters: 0))
        XCTAssertEqual(g.countdown(seconds: 57, meters: 0), 3)
        XCTAssertEqual(g.countdown(seconds: 58.5, meters: 0), 2)
        XCTAssertEqual(g.countdown(seconds: 59.2, meters: 0), 1)
        XCTAssertTrue(g.extendCurrent())
        XCTAssertEqual(g.remaining(seconds: 57, meters: 0), 33)
        g.update(seconds: 60, meters: 0, distanceFresh: false, paused: false)
        XCTAssertEqual(g.index, 0)
        g.update(seconds: 90, meters: 0, distanceFresh: false, paused: false)
        XCTAssertEqual(g.index, 1)
    }

    func testLapsAreStoredPerPhase() async throws {
        let store = try await store()
        var g = WorkoutGuidance(phases: [.init(kind: .warmup, seconds: 60), .init(kind: .work, meters: 400),
                                         .init(kind: .cooldown, seconds: 60)])
        g.update(seconds: 60, meters: 150, distanceFresh: true, paused: false)
        g.update(seconds: 150, meters: 560, distanceFresh: true, paused: false)
        let key = WorkoutKey(deviceId: "phone", startTs: 1_000, sport: "Running")
        await IntervalLibrary.recordLaps(g, seconds: 170, meters: 600, key: key, store: store)
        let laps = try await store.workoutLaps(key: key)
        XCTAssertEqual(laps.map(\.kind), ["warmup", "work", "cooldown"])
        XCTAssertEqual(laps[1].seconds, 90)
        XCTAssertEqual(laps[1].meters, 410)
        XCTAssertEqual(laps[2].seconds, 20)
    }

    func testAStudioSessionBecomesPhases() {
        let session = StudioSession(family: .running, effort: .hard, title: "Hill repeats", weekday: .monday, minutes: 40,
                                    content: .endurance(StudioEndurance(steps: [
                                        StudioStep(role: .warmup, length: .seconds(600), target: .zone(2)),
                                        StudioStep(role: .work, length: .seconds(0), children: [
                                            StudioStep(role: .work, length: .seconds(90), target: .zone(5)),
                                            StudioStep(role: .recover, length: .untilHeartRateBelow(bpm: 120, maxSeconds: 180)),
                                        ], repeats: 3),
                                        StudioStep(role: .cooldown, length: .seconds(300)),
                                    ])))
        let t = IntervalLibrary.fromStudio(session)
        XCTAssertNotNil(t)
        let phases = t?.phases ?? []
        XCTAssertEqual(phases.first?.kind, .warmup)
        XCTAssertEqual(phases.last?.kind, .cooldown)
        XCTAssertEqual(phases.filter { $0.kind == .work }.count, 3)
        XCTAssertEqual(phases.first { $0.kind == .recovery }?.untilBpm, 120)
    }
}
