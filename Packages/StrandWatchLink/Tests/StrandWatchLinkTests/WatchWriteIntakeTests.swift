import XCTest
@testable import StrandWatchLink

/// The phone's order for a watch entry: store it, then remember its id, then acknowledge it. A write that
/// did not reach the store is neither remembered nor acknowledged, so the watch's outbox sends it again.
@MainActor
final class WatchWriteIntakeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_515_200)

    private func entry(_ ml: Double = 250) -> WatchWrite {
        WatchWrite(day: "2026-12-06", loggedAt: t0, kind: .hydration(ml: ml))
    }

    /// A store the test controls: counts every write and fails while `failing` is set.
    private final class FakeStore {
        var failing = false
        var writes: [UUID] = []
        func write(_ id: UUID) -> Bool {
            guard !failing else { return false }
            writes.append(id)
            return true
        }
    }

    func testFailedWriteIsNotRecordedNorAckedAndARetryStoresItOnce() async {
        var persisted: [WatchAppliedWriteRegistry] = []
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { persisted.append($0) }
        let store = FakeStore()
        let w = entry()

        store.failing = true
        let first = await intake.apply(w.id, now: t0) { store.write(w.id) }
        XCTAssertEqual(first, .notStored)
        XCTAssertFalse(first.acknowledges)
        XCTAssertFalse(intake.registry.contains(w.id))
        XCTAssertTrue(persisted.isEmpty, "nothing to remember after a failed write")

        store.failing = false
        let retry = await intake.apply(w.id, now: t0.addingTimeInterval(60)) { store.write(w.id) }
        XCTAssertEqual(retry, .applied)
        XCTAssertTrue(retry.acknowledges)
        XCTAssertEqual(store.writes, [w.id])
        XCTAssertTrue(intake.registry.contains(w.id))
        XCTAssertEqual(persisted.last?.contains(w.id), true)
    }

    func testSuccessfulWriteIsRecordedAndAcked() async {
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        let store = FakeStore()
        let w = entry()
        let outcome = await intake.apply(w.id, now: t0) { store.write(w.id) }
        XCTAssertEqual(outcome, .applied)
        XCTAssertTrue(outcome.acknowledges)
        XCTAssertEqual(intake.recentIds, [w.id])
    }

    func testResendAfterSuccessDoesNotWriteAgainButIsAckedAgain() async {
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        let store = FakeStore()
        let w = entry()
        _ = await intake.apply(w.id, now: t0) { store.write(w.id) }
        let again = await intake.apply(w.id, now: t0.addingTimeInterval(5)) { store.write(w.id) }
        XCTAssertEqual(again, .duplicate)
        XCTAssertTrue(again.acknowledges, "a lost ack is answered again, so the watch stops resending")
        XCTAssertEqual(store.writes, [w.id])
    }

    func testRegistryFromAnEarlierLaunchStillDedupes() async {
        let w = entry()
        var earlier = WatchAppliedWriteRegistry()
        earlier.record(w.id, at: t0)
        let intake = WatchWriteIntake(registry: earlier) { _ in }
        let store = FakeStore()
        let outcome = await intake.apply(w.id, now: t0.addingTimeInterval(5)) { store.write(w.id) }
        XCTAssertEqual(outcome, .duplicate)
        XCTAssertTrue(store.writes.isEmpty)
    }

    /// Two deliveries of one entry, the second arriving while the first is still awaiting the store: the
    /// second neither writes nor acknowledges; the first one's ack settles both.
    func testSecondDeliveryWhileTheFirstIsStoringWritesNothing() async {
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        let store = FakeStore()
        let w = entry()
        var inner: WatchWriteIntake.Outcome?
        let outer = await intake.apply(w.id, now: t0) {
            inner = await intake.apply(w.id, now: self.t0) { store.write(w.id) }
            return store.write(w.id)
        }
        XCTAssertEqual(inner, .inProgress)
        XCTAssertEqual(inner?.acknowledges, false)
        XCTAssertEqual(outer, .applied)
        XCTAssertEqual(store.writes, [w.id])
    }

    /// A failed first delivery does not block the id: the next one may write.
    func testFailureReleasesTheIdForTheNextDelivery() async {
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        let w = entry()
        _ = await intake.apply(w.id, now: t0) { false }
        let next = await intake.apply(w.id, now: t0) { true }
        XCTAssertEqual(next, .applied)
    }

    func testMixedBatchAcksOnlyWhatWasStoredOrRefused() async {
        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        let stored = entry(100), failed = entry(200), refused = entry(300), before = entry(400)
        _ = await intake.apply(before.id, now: t0) { true }

        var ack = WatchAck()
        ack.add(await intake.apply(stored.id, now: t0) { true }, for: stored.id)
        ack.add(await intake.apply(failed.id, now: t0) { false }, for: failed.id)
        ack.add(.rejected("implausible"), for: refused.id)
        ack.add(await intake.apply(before.id, now: t0) { true }, for: before.id)

        XCTAssertEqual(ack.applied, [stored.id, before.id])
        XCTAssertEqual(ack.rejected, [WatchAck.Rejection(id: refused.id, reason: "implausible")])
        XCTAssertFalse(ack.settledIds.contains(failed.id))
        XCTAssertFalse(intake.registry.contains(failed.id))
    }

    /// The watch side of the same contract: an entry the ack leaves out stays in the outbox and is sent
    /// again after its retry pause.
    func testUnacknowledgedEntryStaysInTheOutboxAndIsResent() async {
        let box = WatchOutbox(storage: InMemoryOutboxStorage())
        let ok = entry(100), failed = entry(200)
        [ok, failed].forEach(box.enqueue)
        XCTAssertEqual(box.due(now: t0).count, 2)

        let intake = WatchWriteIntake(registry: WatchAppliedWriteRegistry()) { _ in }
        var ack = WatchAck()
        ack.add(await intake.apply(ok.id, now: t0) { true }, for: ok.id)
        ack.add(await intake.apply(failed.id, now: t0) { false }, for: failed.id)
        box.settle(ack)

        XCTAssertEqual(box.pending, [failed])
        XCTAssertEqual(box.due(now: t0.addingTimeInterval(WatchOutbox.retryDelays[0])), [failed])
    }
}
