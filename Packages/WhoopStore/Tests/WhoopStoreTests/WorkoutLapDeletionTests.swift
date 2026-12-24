import XCTest
@testable import WhoopStore

final class WorkoutLapDeletionTests: XCTestCase {
    func testDeletingAWorkoutTakesItsLaps() async throws {
        let store = try await WhoopStore.inMemory()
        let key = WorkoutKey(deviceId: "strap", startTs: 100, sport: "running")
        try await store.replaceWorkoutLaps([StoredWorkoutLap(index: 0, kind: "work", seconds: 60, meters: 200,
                                                             skipped: false, targetZone: 4)], key: key)
        _ = try await store.deleteWorkouts(deviceId: "strap", sport: "running", from: 100, to: 100)
        let left = try await store.workoutLaps(key: key)
        XCTAssertTrue(left.isEmpty)
    }

    func testAnEditedWorkoutKeepsItsLapsUnderTheNewKey() async throws {
        let store = try await WhoopStore.inMemory()
        let old = WorkoutKey(deviceId: "strap", startTs: 100, sport: "Running")
        let new = WorkoutKey(deviceId: "strap", startTs: 160, sport: "Cycling")
        try await store.replaceWorkoutLaps([StoredWorkoutLap(index: 0, kind: "work", seconds: 60, meters: 200,
                                                             skipped: false, targetZone: 4)], key: old)
        try await store.moveWorkoutLaps(from: old, to: new)
        let left = try await store.workoutLaps(key: old)
        let moved = try await store.workoutLaps(key: new)
        XCTAssertTrue(left.isEmpty)
        XCTAssertEqual(moved.count, 1)
        // An edit of a workout without laps leaves the target's alone.
        try await store.moveWorkoutLaps(from: old, to: new)
        let kept = try await store.workoutLaps(key: new)
        XCTAssertEqual(kept.count, 1)
        try await store.deleteWorkoutLaps(key: new)
        let gone = try await store.workoutLaps(key: new)
        XCTAssertTrue(gone.isEmpty)
    }
}
