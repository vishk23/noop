import Foundation
import XCTest
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore
@testable import NoopCore

/// Android's doors to the safety record and the walking and running plans (Q37, Q67 to Q69).
final class CoreTrainingSafetyTests: XCTestCase {
    func testTheSafetyRecordChangesOnlyThroughTheCore() {
        var json = CoreTrainingSafety.update(["action": "report", "signs": ["chestPain", "nonsense"]], today: "2026-12-01")
        var s = TrainingSafety.Settings.decode(json)
        XCTAssertEqual(s.warningSigns, [.chestPain]); XCTAssertEqual(s.warningSince, "2026-12-01")
        json = CoreTrainingSafety.update(["settings": json, "action": "lifeState", "state": "pregnant"], today: "2026-12-02")
        json = CoreTrainingSafety.update(["settings": json, "action": "pulseMedication", "value": true], today: "2026-12-02")
        json = CoreTrainingSafety.update(["settings": json, "action": "clear"], today: "2026-12-03")
        s = TrainingSafety.Settings.decode(json)
        XCTAssertTrue(s.warningSigns.isEmpty)
        XCTAssertEqual(s.lifeState, .pregnant); XCTAssertEqual(s.lifeStateSince, "2026-12-02")
        XCTAssertEqual(s.pulseMedication, true)
        json = CoreTrainingSafety.update(["settings": json, "action": "pulseMedication"], today: "2026-12-03")
        XCTAssertNil(TrainingSafety.Settings.decode(json).pulseMedication, "an answer can be taken back")
    }

    func testAPlanIsMadeReadAndAnsweredInTheCore() async throws {
        let store = try await WhoopStore.inMemory()
        let raw = try XCTUnwrap(CoreTrainingSafety.make(["kind": "run", "tier": "beginner", "weekdays": [1, 3, 6],
                                                          "startedOn": "2026-11-30"], today: "2026-11-30"))
        XCTAssertNil(CoreTrainingSafety.make(["kind": "run", "weekdays": []], today: "2026-11-30"), "a plan needs days")
        let plan = try XCTUnwrap(LadderPlan.decode(raw))
        _ = await LadderPlanSync.sync(store: store, plan: plan, today: "2026-11-30", holdProgression: false, lightWeek: false)
        let today = try await store.plannedDays(from: "2026-11-30", to: "2026-11-30", source: .runPlan)
        let first = try XCTUnwrap(today.first)
        let answered = await CoreTrainingSafety.answer(["id": first.id, "answer": "painful"], store: store)
        XCTAssertTrue(answered)
        let stored = try await store.plannedDay(id: first.id)
        XCTAssertEqual(stored?.status, .done)
        XCTAssertEqual(stored?.completionEvidence, LadderProgress.painEvidence)
        let state = await CoreTrainingSafety.state(["plan": raw], store: store, today: "2026-11-30", holdProgression: false)
        XCTAssertEqual(state?.step, 0, "a painful session does not move the step")
        XCTAssertEqual(state?.stepCount, LadderCatalog.runWalk.count)
        let refused = await CoreTrainingSafety.answer(["id": "nope", "answer": "done"], store: store)
        XCTAssertFalse(refused)
    }
}
