import Foundation
import XCTest
import StrandTraining
import WhoopStore
@testable import NoopCore

/// The plan book as a thin adapter over the store's `plannedDay` table (the one plan, Training Load plan Q76):
/// `coach-plans.json` is imported by proposal id, once, on upgrade and after a restore brings it back, and every
/// change writes through to the rows.
@MainActor
final class CoachPlanTableTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("plan-table-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var file: URL { directory.appendingPathComponent("coach-plans.json") }

    private func writeFile(_ proposals: [PlanProposal]) throws {
        try JSONEncoder().encode(proposals).write(to: file)
    }

    private func proposal(_ day: String, sport: String = "Zone 2 ride", family: PlanProposal.SportFamily? = .cycling,
                          intent: PlanProposal.Intent = .easy, status: PlanProposal.Status = .accepted,
                          created: TimeInterval) -> PlanProposal {
        PlanProposal(day: day, sport: sport, sportFamily: family, intent: intent, zone: 2, durationMin: 45,
                     rationale: "Keeps the week easy", status: status, goalIds: [UUID()],
                     createdAt: Date(timeIntervalSince1970: created),
                     decidedAt: status == .proposed ? nil : Date(timeIntervalSince1970: created + 60))
    }

    func testUpgradeImportsTheFileLosslessly() async throws {
        let a = proposal("2026-12-01", created: 1_000)
        var b = proposal("2026-12-02", sport: "Upper body lift", family: nil, intent: .moderate, status: .rescheduled,
                         created: 2_000)
        b.rescheduledFrom = "2026-12-01"
        try writeFile([b, a])
        let db = try await WhoopStore.inMemory()
        let plans = CoachPlanStore(fileURL: file)
        await plans.attach(db)

        XCTAssertEqual(plans.proposals, [b, a], "the plan book reads back exactly what the file held, newest first")
        let rows = try await db.plannedDays(source: .coach)
        XCTAssertEqual(Set(rows.map(\.id)), [a.id.uuidString, b.id.uuidString], "ids are the proposal ids")
        let moved = try XCTUnwrap(rows.first { $0.id == b.id.uuidString })
        XCTAssertEqual(moved.status, .moved)
        XCTAssertEqual(moved.movedFrom, "2026-12-01")
        XCTAssertEqual(moved.family, .strength, "a proposal from before families is named from its English words")
        XCTAssertEqual(moved.intent, .moderate)
        let agreed = try XCTUnwrap(rows.first { $0.id == a.id.uuidString })
        XCTAssertEqual(agreed.status, .planned)
        XCTAssertEqual(agreed.family, .cycling)
        XCTAssertEqual(agreed.durationMin, 45)
        XCTAssertEqual(agreed.zone, 2)
    }

    func testImportIsIdempotentAndNeverRewindsTheTable() async throws {
        let a = proposal("2026-12-01", created: 1_000)
        try writeFile([a])
        let db = try await WhoopStore.inMemory()
        let first = CoachPlanStore(fileURL: file)
        await first.attach(db)
        first.complete(a.id)
        await first.flush()
        // A stale copy of the file comes back (the mirror written by an older build).
        try writeFile([a])
        let second = CoachPlanStore(fileURL: file)
        await second.attach(db)
        let rows = try await db.plannedDays(source: .coach)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.status, .done, "the stored row wins over the file")
        XCTAssertEqual(second.proposals.first?.status, .completed)
        XCTAssertEqual(second.proposals.first?.goalIds, a.goalIds, "goal links survive, so attribution keys hold")
    }

    func testRestoringAnOlderBackupBringsItsProposalsBack() async throws {
        let db = try await WhoopStore.inMemory()
        let current = proposal("2026-12-05", created: 5_000)
        try writeFile([current])
        let plans = CoachPlanStore(fileURL: file)
        await plans.attach(db)
        // The restore stages coach.json, whose file holds proposals the table never had.
        let old = proposal("2026-11-01", created: 500)
        try writeFile([old])
        let relaunched = CoachPlanStore(fileURL: file)
        await relaunched.attach(db)
        XCTAssertEqual(Set(relaunched.proposals.map(\.id)), [current.id, old.id])
    }

    func testChangesWriteThroughAndRemovalsDelete() async throws {
        let db = try await WhoopStore.inMemory()
        let plans = CoachPlanStore(loading: false, fileURL: file)
        await plans.attach(db)
        XCTAssertTrue(plans.propose(proposal("2026-12-03", status: .proposed, created: 3_000)))
        let id = try XCTUnwrap(plans.proposals.first?.id)
        await plans.flush()
        var row = try await db.plannedDay(id: id.uuidString)
        XCTAssertEqual(row?.status, .proposed)
        plans.accept(id)
        plans.skip(id, reason: .ill)
        await plans.flush()
        row = try await db.plannedDay(id: id.uuidString)
        XCTAssertEqual(row?.status, .skipped)
        XCTAssertEqual(row?.skipReason, "ill")
        plans.remove(id)
        await plans.flush()
        row = try await db.plannedDay(id: id.uuidString)
        XCTAssertNil(row)
    }

    /// A change made before the table was reachable is not lost to an older row on attach.
    func testChangesBeforeAttachReachTheTable() async throws {
        let a = proposal("2026-12-01", created: 1_000)
        try writeFile([a])
        let db = try await WhoopStore.inMemory()
        await CoachPlanStore(fileURL: file).attach(db)
        let relaunched = CoachPlanStore(fileURL: file)
        relaunched.decline(a.id)
        await relaunched.attach(db)
        let row = try await db.plannedDay(id: a.id.uuidString)
        XCTAssertEqual(row?.status, .declined)
        XCTAssertEqual(relaunched.proposals.first?.status, .declined)
    }

    /// A coach row another surface wrote without the full proposal still reads as one.
    func testRowWithoutDetailReadsFromTheSharedColumns() throws {
        let id = UUID()
        let row = PlannedDay(id: id.uuidString, day: "2026-12-01", source: .coach, intent: .hard, family: .running,
                             title: "Intervals", durationMin: 30, zone: 4, status: .moved, movedFrom: "2026-11-30",
                             createdAt: 100, updatedAt: 200)
        let p = try XCTUnwrap(PlanProposal(plannedDay: row))
        XCTAssertEqual(p.id, id)
        XCTAssertEqual(p.status, .rescheduled)
        XCTAssertEqual(p.rescheduledFrom, "2026-11-30")
        XCTAssertEqual(p.sportFamily, .running)
        XCTAssertEqual(p.intent, .hard)
        XCTAssertNil(PlanProposal(plannedDay: PlannedDay(id: "x", day: "2026-12-01", source: .walkPlan, intent: .easy,
                                                         title: "Walk", createdAt: 0, updatedAt: 0)))
    }

    /// A change made while `attach` waits on the store lands in the table and in the plan book.
    func testAChangeDuringAttachIsKept() async throws {
        let a = proposal("2026-12-01", created: 1_000)
        try writeFile([a])
        let db = try await WhoopStore.inMemory()
        let plans = CoachPlanStore(fileURL: file)
        let attaching = Task { await plans.attach(db) }
        await Task.yield()
        let b = proposal("2026-12-04", sport: "Easy run", family: .running, status: .proposed, created: 4_000)
        XCTAssertTrue(plans.propose(b))
        plans.decline(a.id)
        await attaching.value
        await plans.flush()
        XCTAssertEqual(plans.proposals.first { $0.id == a.id }?.status, .declined)
        XCTAssertTrue(plans.proposals.contains { $0.day == "2026-12-04" })
        let rows = try await db.plannedDays(source: .coach)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.id == a.id.uuidString }?.status, .declined)
    }

    /// A removal made before the table was reachable is not brought back by the stored row.
    func testARemovalBeforeAttachStaysRemoved() async throws {
        let a = proposal("2026-12-01", created: 1_000)
        try writeFile([a])
        let db = try await WhoopStore.inMemory()
        await CoachPlanStore(fileURL: file).attach(db)
        let relaunched = CoachPlanStore(fileURL: file)
        relaunched.remove(a.id)
        await relaunched.attach(db)
        XCTAssertTrue(relaunched.proposals.isEmpty)
        let row = try await db.plannedDay(id: a.id.uuidString)
        XCTAssertNil(row)
    }
}
