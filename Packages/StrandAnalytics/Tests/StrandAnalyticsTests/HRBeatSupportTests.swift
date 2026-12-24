import XCTest
@testable import StrandAnalytics
import WhoopProtocol

/// #84: WHOOP 4.0 HR seconds without beat support. Synthetic data only, shaped like the real records the
/// issue describes (1 Hz HR, R-R timestamped to the record that carried them).
final class HRBeatSupportTests: XCTestCase {

    // The gate is off by default (#111); these tests describe the rule itself, so they switch it on.
    override func setUp() { super.setUp(); HRBeatSupport.setEnabled(true) }
    override func tearDown() { HRBeatSupport.setEnabled(false); super.tearDown() }

    // MARK: - helpers

    private func hr(_ range: Range<Int>, _ bpm: (Int) -> Int) -> [HRSample] {
        range.map { HRSample(ts: $0, bpm: bpm($0)) }
    }

    /// One beat every `every` seconds over `range` (an R-R of 60000/bpm ms, the value is not read by the rule).
    private func beats(_ range: Range<Int>, every: Int = 1, rrMs: Int = 800) -> [RRInterval] {
        stride(from: range.lowerBound, to: range.upperBound, by: every).map { RRInterval(ts: $0, rrMs: rrMs) }
    }

    /// Wrist motion the detector counts as active (the alternating pattern its own tests use), else still.
    private func gravity(_ range: Range<Int>, moving: (Int) -> Bool) -> [GravitySample] {
        range.map { GravitySample(ts: $0, x: moving($0) ? Double($0 % 2) * 0.5 : 0.0, y: 0, z: 1) }
    }

    // MARK: - the rule

    func testBeatlessSecondsAreUnsupportedWhenTheDayHasBeats() {
        // 600 s of HR 95 with no R-R, after an hour that carried beats (so the day has R-R at all).
        let h = hr(0..<4200) { _ in 95 }
        let r = beats(0..<3600)
        let mask = HRBeatSupport.unsupportedMask(hr: h, rr: r)
        // Every second further than the window from the last beat is unsupported.
        XCTAssertTrue(mask[(3600 + HRBeatSupport.windowS + 1)...].allSatisfy { $0 })
        XCTAssertFalse(mask[..<3600].contains(true))
    }

    func testOneBeatPerSecondIsSupported() {
        let h = hr(0..<600) { _ in 95 }
        XCTAssertFalse(HRBeatSupport.unsupportedMask(hr: h, rr: beats(0..<600)).contains(true))
    }

    func testOneBeatEveryTwentySecondsIsUnsupported() {
        // ~0.05 beats per HR second, under the 0.1 threshold, everywhere including the day's edges.
        let h = hr(0..<600) { _ in 95 }
        XCTAssertTrue(HRBeatSupport.unsupportedMask(hr: h, rr: beats(0..<600, every: 20)).allSatisfy { $0 })
    }

    func testTheWindowIsClippedAtTheEdgesOfTheDay() {
        // The first and last seconds see a half window. Beats only in the first 30 s: the first second's window
        // (0…30) holds 30 beats for 31 HR seconds, so it is supported; the last second's holds none.
        let h = hr(0..<600) { _ in 95 }
        let mask = HRBeatSupport.unsupportedMask(hr: h, rr: beats(0..<30))
        XCTAssertFalse(mask.first!)
        XCTAssertTrue(mask.last!)
    }

    func testADayWithoutAnyBeatsKeepsAllItsHR() {
        let h = hr(0..<600) { _ in 95 }
        XCTAssertFalse(HRBeatSupport.unsupportedMask(hr: h, rr: []).contains(true))
        let g = HRBeatSupport.gate(hr: h, rr: [], family: .whoop4)
        XCTAssertEqual(g.hr, h)
        XCTAssertTrue(g.breaks.isEmpty)
    }

    func testOnlyWhoop4IsGated() {
        let h = hr(0..<4200) { _ in 95 }
        let r = beats(0..<3600)
        for family in [DeviceFamily.whoop5] {
            let g = HRBeatSupport.gate(hr: h, rr: r, family: family)
            XCTAssertEqual(g.hr, h, "\(family) must not be gated")
            XCTAssertEqual(g.unsupportedCount, 0)
        }
        XCTAssertEqual(HRBeatSupport.gate(hr: h, rr: r, family: nil).hr, h)
        XCTAssertLessThan(HRBeatSupport.gate(hr: h, rr: r, family: .whoop4).hr.count, h.count)
    }

    func testBreaksAreRunsOfAtLeastAMinute() {
        // Beats everywhere except a 40 s hole and a 10 min hole (plus the window either side of each).
        let h = hr(0..<3000) { _ in 95 }
        let r = beats(0..<1000) + beats(1040..<2000) + beats(2600..<3000)
        let g = HRBeatSupport.gate(hr: h, rr: r, family: .whoop4)
        XCTAssertEqual(g.breaks.count, 1, "the 40 s hole is left out but is not a break")
        XCTAssertTrue(g.breaks[0].lowerBound > 2000 && g.breaks[0].upperBound < 2600)
        XCTAssertGreaterThanOrEqual(g.breaks[0].upperBound - g.breaks[0].lowerBound, HRBeatSupport.minBreakS)
        XCTAssertEqual(g.hr.count + g.unsupportedCount, h.count)
    }

    func testBreakLookups() {
        let b = [10...20, 50...60]
        XCTAssertTrue(HRBeatSupport.breakOverlaps(b, from: 15, to: 15))
        XCTAssertTrue(HRBeatSupport.breakOverlaps(b, from: 0, to: 10))
        XCTAssertFalse(HRBeatSupport.breakOverlaps(b, from: 21, to: 49))
        XCTAssertTrue(HRBeatSupport.breakOverlaps(b, from: 21, to: 50))
        XCTAssertFalse(HRBeatSupport.breakOverlaps([], from: 0, to: 100))
        XCTAssertEqual(HRBeatSupport.lastBreakEnd(before: 49, in: b), 20)
        XCTAssertNil(HRBeatSupport.lastBreakEnd(before: 15, in: b))
    }

    // MARK: - workout detection

    /// 2 h at HR 140 (resting 52) with the wrist moving, inside a still day that carries beats.
    private func effortDay(beatsDuringEffort: Bool) -> (hr: [HRSample], rr: [RRInterval], grav: [GravitySample]) {
        let effort = 3600..<10800
        let h = hr(0..<14400) { effort.contains($0) ? 140 : 52 }
        let r = beats(0..<3600) + (beatsDuringEffort ? beats(effort) : []) + beats(10800..<14400)
        return (h, r, gravity(0..<14400) { effort.contains($0) })
    }

    func testABeatlessEffortIsNotAWorkout() {
        let d = effortDay(beatsDuringEffort: false)
        XCTAssertFalse(WorkoutDetector.detect(hr: d.hr, gravity: d.grav, restingHR: 52, age: 30).isEmpty,
                       "precondition: without the gate this is detected")
        let g = HRBeatSupport.gate(hr: d.hr, rr: d.rr, family: .whoop4)
        let sessions = WorkoutDetector.detect(hr: g.hr, gravity: d.grav, restingHR: 52, age: 30, hrBreaks: g.breaks)
        XCTAssertTrue(sessions.isEmpty, "a beatless effort was detected: \(sessions.map { ($0.start, $0.end) })")
    }

    func testABeatBackedEffortIsStillAWorkout() {
        let d = effortDay(beatsDuringEffort: true)
        let g = HRBeatSupport.gate(hr: d.hr, rr: d.rr, family: .whoop4)
        XCTAssertTrue(g.breaks.isEmpty)
        let gated = WorkoutDetector.detect(hr: g.hr, gravity: d.grav, restingHR: 52, age: 30, hrBreaks: g.breaks)
        let plain = WorkoutDetector.detect(hr: d.hr, gravity: d.grav, restingHR: 52, age: 30)
        XCTAssertEqual(gated.count, 1)
        XCTAssertEqual(gated.map { $0.start }, plain.map { $0.start })
        XCTAssertEqual(gated.map { $0.end }, plain.map { $0.end })
    }

    func testABeatlessStretchSplitsTheWorkoutInsteadOfBeingBridged() {
        // 30 min beat-backed HR 150, 10 min beatless HR 150, 30 min beat-backed HR 150, motion throughout.
        let a = 3600..<5400, gap = 5400..<6000, b = 6000..<7800
        let h = hr(0..<10800) { (a.contains($0) || gap.contains($0) || b.contains($0)) ? 150 : 52 }
        let r = beats(0..<5400) + beats(6000..<10800)
        let grav = gravity(0..<10800) { $0 >= a.lowerBound && $0 < b.upperBound }
        XCTAssertEqual(WorkoutDetector.detect(hr: h, gravity: grav, restingHR: 52, age: 30).count, 1,
                       "precondition: without the gate it is one workout")
        let g = HRBeatSupport.gate(hr: h, rr: r, family: .whoop4)
        XCTAssertEqual(g.breaks.count, 1)
        let sessions = WorkoutDetector.detect(hr: g.hr, gravity: grav, restingHR: 52, age: 30, hrBreaks: g.breaks)
        XCTAssertEqual(sessions.count, 2)
        for s in sessions {
            XCTAssertFalse(HRBeatSupport.breakOverlaps(g.breaks, from: s.start, to: s.end),
                           "a session spans the break: \(s.start)…\(s.end)")
        }
    }

    /// The 2026-12-03 afternoon pattern: a resting wearer (the reference watch read 66–76) with poor contact,
    /// three hours where 77 % of HR seconds carry no beats and read high and jumpy, the rest read ~70 with beats.
    func testAPoorContactRestingAfternoonScoresNoWorkout() {
        let span = 0..<10800
        // 10 min blocks: beat-backed for 140 s at ~70 bpm, beatless for 460 s jumping 90–135 bpm.
        func beatless(_ t: Int) -> Bool { t % 600 >= 140 }
        let h = hr(span) { t in beatless(t) ? 90 + (t * 37) % 46 : 68 + t % 6 }
        let r = span.filter { !beatless($0) }.map { RRInterval(ts: $0, rrMs: 870) }
        // An arm that shifts now and then: active in short bursts.
        let grav = gravity(span) { $0 % 120 < 70 }
        let g = HRBeatSupport.gate(hr: h, rr: r, family: .whoop4)
        let unsupportedShare = Double(g.unsupportedCount) / Double(h.count)
        XCTAssertGreaterThan(unsupportedShare, 0.6)
        let gated = WorkoutDetector.detect(hr: g.hr, gravity: grav, restingHR: 60, age: 30, hrBreaks: g.breaks)
        XCTAssertTrue(gated.isEmpty, "detected \(gated.map { ($0.end - $0.start) / 60 }) min")
        // And Effort scores the afternoon like the same afternoon with the beatless seconds removed.
        let profileMax = 190.0
        let gatedStrain = StrainScorer.strain(g.hr, maxHR: profileMax, restingHR: 60)
        let plainStrain = StrainScorer.strain(h, maxHR: profileMax, restingHR: 60)
        XCTAssertLessThan(gatedStrain ?? 0, plainStrain ?? 0)
        XCTAssertEqual(gatedStrain, StrainScorer.strain(zip(h, HRBeatSupport.unsupportedMask(hr: h, rr: r))
            .filter { !$0.1 }.map { $0.0 }, maxHR: profileMax, restingHR: 60))
    }

    func testOtherFamiliesKeepTheirWorkouts() {
        // A WHOOP 5-shaped day with sparse R-R: the same input as the beatless effort, ungated.
        let d = effortDay(beatsDuringEffort: false)
        let g = HRBeatSupport.gate(hr: d.hr, rr: d.rr, family: .whoop5)
        XCTAssertEqual(WorkoutDetector.detect(hr: g.hr, gravity: d.grav, restingHR: 52, age: 30, hrBreaks: g.breaks).count,
                       WorkoutDetector.detect(hr: d.hr, gravity: d.grav, restingHR: 52, age: 30).count)
    }

    // MARK: - several sources (the stress union)

    func testImportedHROnlyHoursKeepEverySecondNextToAWhoop4WithBeats() {
        // The strap: beats for its first hour only, then 600 s of beatless HR. An import (canonical id, no
        // registry family, no R-R) covers a later hour the strap does not.
        let strap = HRBeatSupport.Source(hr: hr(0..<4200) { _ in 95 }, rr: beats(0..<3600), family: .whoop4)
        let imported = HRBeatSupport.Source(hr: hr(7200..<10_800) { _ in 70 }, rr: [], family: nil)
        let out = HRBeatSupport.gateUnion([strap, imported])
        // Every imported second survives: the strap's beats never judge another source.
        XCTAssertEqual(out.filter { $0.ts >= 7200 }.count, 3600)
        // The strap's own beatless seconds are still left out.
        XCTAssertFalse(out.contains { $0.ts > 3600 + HRBeatSupport.windowS && $0.ts < 4200 })
        // The pre-fix shape, one family over the merged arrays, lost the imported hour: this is the regression.
        let merged = HRBeatSupport.gate(hr: strap.hr + imported.hr, rr: strap.rr, family: .whoop4).hr
        XCTAssertEqual(merged.filter { $0.ts >= 7200 }.count, 0)
    }

    func testAWhoop4SourceWithoutBeatsIsNotJudgedByAnotherSourcesBeats() {
        let active = HRBeatSupport.Source(hr: hr(0..<600) { _ in 60 }, rr: beats(0..<600), family: .whoop4)
        let older = HRBeatSupport.Source(hr: hr(1000..<1600) { _ in 80 }, rr: [], family: .whoop4)
        XCTAssertEqual(HRBeatSupport.gateUnion([active, older]).count, 1200)
    }

    func testADuplicateOfADroppedSecondStaysOut() {
        // The same beatless strap seconds also banked under the canonical id (same bpm): not refilled.
        let h = hr(0..<4200) { _ in 95 }
        let strap = HRBeatSupport.Source(hr: h, rr: beats(0..<3600), family: .whoop4)
        let copy = HRBeatSupport.Source(hr: h, rr: [], family: nil)
        XCTAssertEqual(HRBeatSupport.gateUnion([strap, copy]), HRBeatSupport.gate(hr: h, rr: strap.rr, family: .whoop4).hr)
    }

    func testAnIndependentReadingAtADroppedSecondIsKept() {
        // A later source measured those seconds differently (an import at 70 bpm): its own reading is used.
        let h = hr(0..<4200) { _ in 95 }
        let strap = HRBeatSupport.Source(hr: h, rr: beats(0..<3600), family: .whoop4)
        let other = HRBeatSupport.Source(hr: hr(3700..<4200) { _ in 70 }, rr: [], family: nil)
        let out = HRBeatSupport.gateUnion([strap, other])
        let late = out.filter { $0.ts >= 3700 }
        XCTAssertEqual(late.count, 500)
        XCTAssertTrue(late.allSatisfy { $0.bpm == 70 })
        // Where the strap's second is supported, the strap still wins.
        XCTAssertTrue(out.filter { $0.ts < 3600 }.allSatisfy { $0.bpm == 95 })
    }

    func testOneSourceMatchesTheSingleSourceGate() {
        let h = hr(0..<4200) { $0 % 7 + 80 }, r = beats(0..<3600, every: 3)
        XCTAssertEqual(HRBeatSupport.gateUnion([HRBeatSupport.Source(hr: h, rr: r, family: .whoop4)]),
                       HRBeatSupport.gate(hr: h, rr: r, family: .whoop4).hr)
        XCTAssertEqual(HRBeatSupport.gateUnion([HRBeatSupport.Source(hr: h, rr: r, family: .whoop5)]), h)
    }

    func testAnUncapturedGapDoesNotCountTowardABreak() {
        // 40 s beatless, a 10-minute gap with no HR at all, 40 s beatless: two short runs, no break.
        let h = hr(0..<3600) { _ in 60 } + hr(3600..<3640) { _ in 95 } + hr(4240..<4280) { _ in 95 }
        let g = HRBeatSupport.gate(hr: h, rr: beats(0..<3600), family: .whoop4)
        XCTAssertTrue(g.breaks.isEmpty)
        XCTAssertGreaterThan(g.unsupportedCount, 0)
        // A 90 s beatless stretch with no gap is still one break.
        let h2 = hr(0..<3600) { _ in 60 } + hr(3600..<3690) { _ in 95 }
        XCTAssertEqual(HRBeatSupport.gate(hr: h2, rr: beats(0..<3600), family: .whoop4).breaks.count, 1)
    }

    func testAWhollyBeatlessReadIsGatedWhenTheSourceRecordsBeats() {
        // A session read whose window holds no beats: kept whole by default (nothing says the source records
        // beats), gated whole when the caller found beats around it.
        let h = hr(0..<600) { _ in 140 }
        XCTAssertEqual(HRBeatSupport.gate(hr: h, rr: [], family: .whoop4).hr.count, 600)
        XCTAssertEqual(HRBeatSupport.gate(hr: h, rr: [], family: .whoop4, beatsRecorded: true).hr.count, 0)
        XCTAssertEqual(HRBeatSupport.gate(hr: h, rr: [], family: .whoop4, beatsRecorded: false).hr.count, 600)
        XCTAssertEqual(HRBeatSupport.gateUnion([HRBeatSupport.Source(hr: h, rr: [], family: .whoop4,
                                                                     beatsRecorded: true)]).count, 0)
    }
}

/// #111: a WHOOP 4.0 records no R-R while the wearer exercises, so the gate removed the training itself. It is
/// off by default; a WHOOP 4.0 day whose exercise carries no beats keeps its heart rate, its workout and its
/// Effort.
final class HRBeatSupportDefaultOffTests: XCTestCase {

    func testTheGateIsOffByDefault() {
        XCTAssertFalse(HRBeatSupport.isEnabled)
        XCTAssertFalse(HRBeatSupport.applies(to: .whoop4))
    }

    func testABeatlessWorkoutOnAWhoop4KeepsItsEffort() {
        // Resting 52 with one beat a second, two hours at 140 with the wrist moving and no beats at all, then rest.
        let effort = 3600..<10_800
        let h = (0..<14_400).map { HRSample(ts: $0, bpm: effort.contains($0) ? 140 : 52) }
        let r = (Array(0..<3600) + Array(10_800..<14_400)).map { RRInterval(ts: $0, rrMs: 1150) }
        let grav = (0..<14_400).map { t in
            GravitySample(ts: t, x: effort.contains(t) ? Double(t % 2) * 0.5 : 0.0, y: 0, z: 1)
        }
        let g = HRBeatSupport.gate(hr: h, rr: r, family: .whoop4)
        XCTAssertEqual(g.hr, h)
        XCTAssertTrue(g.breaks.isEmpty)
        XCTAssertEqual(g.unsupportedCount, 0)
        XCTAssertEqual(HRBeatSupport.gateUnion([HRBeatSupport.Source(hr: h, rr: r, family: .whoop4)]), h)
        XCTAssertEqual(WorkoutDetector.detect(hr: g.hr, gravity: grav, restingHR: 52, age: 30, hrBreaks: g.breaks).count, 1)
        let strain = StrainScorer.strain(g.hr, maxHR: 190, restingHR: 52) ?? 0
        XCTAssertGreaterThan(strain, 0, "the day's Effort fell to zero")
        XCTAssertEqual(strain, StrainScorer.strain(h, maxHR: 190, restingHR: 52) ?? 0)
    }
}
