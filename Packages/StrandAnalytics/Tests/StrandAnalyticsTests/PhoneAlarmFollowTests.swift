import XCTest
@testable import StrandAnalytics

final class PhoneAlarmFollowTests: XCTestCase {
    private let now = 1_800_000_000

    // MARK: plan

    func testOffMeansNothingWhateverTheSource() {
        let p = PhoneAlarmFollow.plan(enabled: false, followsPhone: true, phoneAlarmEpoch: now + 3600,
                                      scheduleEpoch: now + 7200, now: now)
        XCTAssertNil(p.fireEpoch)
        XCTAssertEqual(p.source, .phone)
        let q = PhoneAlarmFollow.plan(enabled: false, followsPhone: false, phoneAlarmEpoch: nil,
                                      scheduleEpoch: now + 7200, now: now)
        XCTAssertNil(q.fireEpoch)
        XCTAssertEqual(q.source, .schedule)
    }

    func testOwnScheduleWhenNotFollowing() {
        let p = PhoneAlarmFollow.plan(enabled: true, followsPhone: false, phoneAlarmEpoch: now + 3600,
                                      scheduleEpoch: now + 7200, now: now)
        XCTAssertEqual(p, .init(fireEpoch: now + 7200, source: .schedule))
    }

    func testPhoneAlarmReplacesTheScheduleEvenWhenLater() {
        let p = PhoneAlarmFollow.plan(enabled: true, followsPhone: true, phoneAlarmEpoch: now + 9000,
                                      scheduleEpoch: now + 3600, now: now)
        XCTAssertEqual(p, .init(fireEpoch: now + 9000, source: .phone))
    }

    func testNoPhoneAlarmKeepsTheStrapQuietInsteadOfFallingBack() {
        let p = PhoneAlarmFollow.plan(enabled: true, followsPhone: true, phoneAlarmEpoch: nil,
                                      scheduleEpoch: now + 3600, now: now)
        XCTAssertEqual(p, .init(fireEpoch: nil, source: .phone))
    }

    func testPastOrFarPhoneAlarmIsNotArmed() {
        for epoch in [now - 60, now, now + PhoneAlarmFollow.horizonSeconds + 1] {
            let p = PhoneAlarmFollow.plan(enabled: true, followsPhone: true, phoneAlarmEpoch: epoch,
                                          scheduleEpoch: nil, now: now)
            XCTAssertNil(p.fireEpoch, "\(epoch - now)")
        }
        let edge = PhoneAlarmFollow.plan(enabled: true, followsPhone: true,
                                         phoneAlarmEpoch: now + PhoneAlarmFollow.horizonSeconds,
                                         scheduleEpoch: nil, now: now)
        XCTAssertEqual(edge.fireEpoch, now + PhoneAlarmFollow.horizonSeconds)
    }

    func testPastScheduleEpochIsNotArmed() {
        let p = PhoneAlarmFollow.plan(enabled: true, followsPhone: false, phoneAlarmEpoch: nil,
                                      scheduleEpoch: now - 1, now: now)
        XCTAssertNil(p.fireEpoch)
    }

    // MARK: remember (Android's next-alarm readout)

    func testAnotherAppsAlarmIsRemembered() {
        XCTAssertEqual(PhoneAlarmFollow.remember(systemNextEpoch: now + 100, systemNextIsOwn: false,
                                                 remembered: now + 50, now: now), now + 100)
    }

    func testNoAlarmAtAllForgets() {
        XCTAssertNil(PhoneAlarmFollow.remember(systemNextEpoch: nil, systemNextIsOwn: false,
                                               remembered: now + 500, now: now))
    }

    func testOwnAlarmNextKeepsTheLaterRememberedOne() {
        XCTAssertEqual(PhoneAlarmFollow.remember(systemNextEpoch: now + 100, systemNextIsOwn: true,
                                                 remembered: now + 500, now: now), now + 500)
        // Same minute as NOOP's own: still the wearer's.
        XCTAssertEqual(PhoneAlarmFollow.remember(systemNextEpoch: now + 100, systemNextIsOwn: true,
                                                 remembered: now + 100, now: now), now + 100)
    }

    func testOwnAlarmNeverFollowsItself() {
        XCTAssertNil(PhoneAlarmFollow.remember(systemNextEpoch: now + 100, systemNextIsOwn: true,
                                               remembered: nil, now: now))
    }

    func testRememberedAlarmEarlierThanOwnWasDeleted() {
        // Were it still set, the system would have reported it instead of NOOP's own.
        XCTAssertNil(PhoneAlarmFollow.remember(systemNextEpoch: now + 500, systemNextIsOwn: true,
                                               remembered: now + 100, now: now))
    }

    func testRememberedAlarmThatRangIsForgotten() {
        XCTAssertNil(PhoneAlarmFollow.remember(systemNextEpoch: now + 500, systemNextIsOwn: true,
                                               remembered: now - 10, now: now))
    }

    // MARK: Shortcut time (Apple)

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testPassedTimeTodayMeansTomorrow() {
        let now = date(2026, 12, 10, 22, 0)
        let got = PhoneAlarmFollow.epoch(forShortcutTime: date(2026, 12, 10, 6, 30), now: now, calendar: utc)
        XCTAssertEqual(got, Int(date(2026, 12, 11, 6, 30).timeIntervalSince1970))
    }

    func testFutureDateIsTakenAsItIs() {
        let now = date(2026, 12, 10, 22, 0)
        let thursday = date(2026, 12, 12, 7, 15)
        XCTAssertEqual(PhoneAlarmFollow.epoch(forShortcutTime: thursday, now: now, calendar: utc),
                       Int(thursday.timeIntervalSince1970))
    }

    func testOldDateIsReadAsTimeOfDay() {
        let now = date(2026, 12, 10, 5, 0)
        let got = PhoneAlarmFollow.epoch(forShortcutTime: date(2001, 1, 1, 6, 45), now: now, calendar: utc)
        XCTAssertEqual(got, Int(date(2026, 12, 10, 6, 45).timeIntervalSince1970))
    }

    func testFarFutureDateIsReadAsTimeOfDay() {
        let now = date(2026, 12, 10, 5, 0)
        let got = PhoneAlarmFollow.epoch(forShortcutTime: date(2027, 3, 1, 6, 45), now: now, calendar: utc)
        XCTAssertEqual(got, Int(date(2026, 12, 10, 6, 45).timeIntervalSince1970))
    }
}
