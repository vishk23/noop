import XCTest
import Foundation
import WhoopProtocol
import StrandCore
@testable import Strand

/// Pins the app's durable manual-workout store (#529): the persist -> rehydrate round-trip that lets a
/// manually-started session survive iOS killing the app mid-session so it can still be ended and saved.
/// The journal itself (append-only log, torn tails, migration decision) is covered in StrandCore's
/// `ActiveWorkoutJournalTests`; this covers the app's wiring of it to the old `UserDefaults` key.
final class ActiveWorkoutPersistenceTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ActiveWorkoutPersistenceTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func journal() -> ActiveWorkoutJournal { ActiveWorkoutJournal(directory: directory) }

    private func snapshot(
        startSec: Int = 1_700_000_000,
        sport: String = "Tennis",
        samples: [HRSample] = [HRSample(ts: 1_700_000_001, bpm: 120), HRSample(ts: 1_700_000_061, bpm: 145)],
        targetZone: Int? = nil
    ) -> ActiveWorkoutPersistence.Snapshot {
        ActiveWorkoutPersistence.Snapshot(startSec: startSec, sport: sport, samples: samples,
                                          avgHr: 133, peakHr: 145, liveStrain: 8.4, targetZone: targetZone)
    }

    /// A throwaway, isolated defaults suite so the test never touches the real store.
    private func freshDefaults() -> UserDefaults {
        let name = "test.activeWorkout.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testStoreLoadClearRoundTrip() {
        let defaults = freshDefaults()
        let j = journal()
        XCTAssertNil(ActiveWorkoutPersistence.load(from: j, legacy: defaults))
        let snap = snapshot()
        ActiveWorkoutPersistence.store(snap, in: j)
        XCTAssertEqual(ActiveWorkoutPersistence.load(from: j, legacy: defaults), snap)
        // Ending the session clears it: a relaunch then rehydrates nothing.
        ActiveWorkoutPersistence.clear(from: j, legacy: defaults)
        XCTAssertNil(ActiveWorkoutPersistence.load(from: journal(), legacy: defaults))
    }

    func testStoreNeverWritesUserDefaults() {
        let defaults = freshDefaults()
        ActiveWorkoutPersistence.store(snapshot(), in: journal())
        XCTAssertNil(defaults.object(forKey: ActiveWorkoutPersistence.defaultsKey))
    }

    func testAWorkoutRunningAcrossTheUpdateIsRestoredFromTheOldKeyAndTheKeyRemoved() {
        let defaults = freshDefaults()
        let snap = snapshot(targetZone: 3)
        defaults.set(ActiveWorkoutPersistence.encode(snap), forKey: ActiveWorkoutPersistence.defaultsKey)
        XCTAssertEqual(ActiveWorkoutPersistence.load(from: journal(), legacy: defaults), snap)
        XCTAssertNil(defaults.object(forKey: ActiveWorkoutPersistence.defaultsKey))
        // The next launch restores it from the journal alone.
        XCTAssertEqual(ActiveWorkoutPersistence.load(from: journal(), legacy: defaults), snap)
    }

    func testClearAlsoRemovesALeftoverOldKey() {
        let defaults = freshDefaults()
        defaults.set(ActiveWorkoutPersistence.encode(snapshot()), forKey: ActiveWorkoutPersistence.defaultsKey)
        ActiveWorkoutPersistence.clear(from: journal(), legacy: defaults)
        XCTAssertNil(defaults.object(forKey: ActiveWorkoutPersistence.defaultsKey))
        XCTAssertNil(ActiveWorkoutPersistence.load(from: journal(), legacy: defaults))
    }

    func testLastTargetPreferenceIsValidatedAndCanReturnToNoCoach() {
        let defaults = freshDefaults()
        XCTAssertNil(ZoneTrainingPrefs.lastTargetZone(defaults))
        ZoneTrainingPrefs.setLastTargetZone(4, defaults)
        XCTAssertEqual(ZoneTrainingPrefs.lastTargetZone(defaults), 4)
        defaults.set(99, forKey: ZoneTrainingPrefs.lastTargetZoneKey)
        XCTAssertNil(ZoneTrainingPrefs.lastTargetZone(defaults))
        ZoneTrainingPrefs.setLastTargetZone(nil, defaults)
        XCTAssertNil(defaults.object(forKey: ZoneTrainingPrefs.lastTargetZoneKey))
    }
}
