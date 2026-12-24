import XCTest
@testable import StrandAnalytics

final class StrapBatteryStatusTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    /// 2026-12-06 09:41 Berlin.
    private var now: Int {
        Int(calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9, minute: 41))!.timeIntervalSince1970)
    }

    private func at(day: Int, hour: Int, minute: Int) -> Int {
        Int(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!.timeIntervalSince1970)
    }

    private func resolve(link: StrapBatteryStatus.Link = .notConnected, strapIsActive: Bool = true,
                         livePercent: Double? = nil, liveReadAt: Int? = nil, liveCharging: Bool? = nil,
                         stored: StrapBatteryStatus.Reading? = nil, wrist: Bool? = nil) -> StrapBatteryStatus {
        StrapBatteryStatus.resolve(strapIsActive: strapIsActive, link: link, livePercent: livePercent,
                                   liveReadAt: liveReadAt, liveCharging: liveCharging, stored: stored,
                                   wristThisLink: wrist, now: now, calendar: calendar)
    }

    /// The case that started this: disconnected, the link still holds 68 % and the store has the reading
    /// with its time. The page and the settings both get 68 % and the time it was read.
    func testDisconnectedShowsTheStoredReadingWithItsTime() {
        let read = at(day: 6, hour: 7, minute: 2)
        let s = resolve(livePercent: 68, stored: .init(percent: 68, readAt: read))
        XCTAssertEqual(s.percent, 68)
        XCTAssertEqual(s.readAt, read)
        XCTAssertEqual(s.age, .today)
        XCTAssertFalse(s.isLive)
        XCTAssertFalse(s.charging)
    }

    func testNeverReadHasNoLevel() {
        let s = resolve()
        XCTAssertNil(s.percent)
        XCTAssertNil(s.readAt)
        XCTAssertNil(s.age)
    }

    func testNewerReadingWins() {
        let older = at(day: 5, hour: 22, minute: 10)
        let newer = at(day: 6, hour: 9, minute: 0)
        XCTAssertEqual(resolve(livePercent: 50, liveReadAt: newer, stored: .init(percent: 60, readAt: older)).percent, 50)
        XCTAssertEqual(resolve(livePercent: 50, liveReadAt: older, stored: .init(percent: 60, readAt: newer)).percent, 60)
    }

    func testUntimedLiveLevelCountsAsNowOnlyWhileConnected() {
        let connected = resolve(link: .connected, livePercent: 41)
        XCTAssertEqual(connected.percent, 41)
        XCTAssertEqual(connected.readAt, now)
        XCTAssertEqual(connected.age, .justNow)
        XCTAssertTrue(connected.isLive)

        // Disconnected with no time and nothing stored: the level is shown, its age is not claimed.
        let offline = resolve(livePercent: 41)
        XCTAssertEqual(offline.percent, 41)
        XCTAssertNil(offline.readAt)
        XCTAssertNil(offline.age)

        // Disconnected with a stored reading: the timed one wins over the untimed one.
        let stored = at(day: 4, hour: 12, minute: 0)
        XCTAssertEqual(resolve(livePercent: 41, stored: .init(percent: 44, readAt: stored)).percent, 44)
    }

    func testChargingAndWristOnlyWhileConnected() {
        let on = resolve(link: .connected, livePercent: 80, liveCharging: true, wrist: false)
        XCTAssertTrue(on.charging)
        XCTAssertEqual(on.onWrist, false)

        let off = resolve(link: .notConnected, livePercent: 80, liveCharging: true, wrist: true)
        XCTAssertFalse(off.charging)
        XCTAssertNil(off.onWrist)

        let searching = resolve(link: .searching, livePercent: 80, liveCharging: true, wrist: true)
        XCTAssertFalse(searching.charging)
        XCTAssertNil(searching.onWrist)
    }

    func testAnotherActiveDeviceShowsNoStrapLevel() {
        let s = resolve(link: .connected, strapIsActive: false, livePercent: 72,
                        stored: .init(percent: 72, readAt: now - 60))
        XCTAssertFalse(s.strapIsActive)
        XCTAssertNil(s.percent)
    }

    func testLevelIsClamped() {
        XCTAssertEqual(resolve(link: .connected, livePercent: 104).percent, 100)
        XCTAssertEqual(resolve(link: .connected, livePercent: -3).percent, 0)
    }

    func testAgeBands() {
        XCTAssertEqual(StrapBatteryStatus.age(of: now - 90, now: now, calendar: calendar), .justNow)
        XCTAssertEqual(StrapBatteryStatus.age(of: now + 300, now: now, calendar: calendar), .justNow)
        XCTAssertEqual(StrapBatteryStatus.age(of: at(day: 6, hour: 0, minute: 5), now: now, calendar: calendar), .today)
        XCTAssertEqual(StrapBatteryStatus.age(of: at(day: 5, hour: 23, minute: 59), now: now, calendar: calendar), .yesterday)
        XCTAssertEqual(StrapBatteryStatus.age(of: at(day: 5, hour: 0, minute: 0), now: now, calendar: calendar), .yesterday)
        XCTAssertEqual(StrapBatteryStatus.age(of: at(day: 4, hour: 23, minute: 59), now: now, calendar: calendar), .earlier)
    }
}
