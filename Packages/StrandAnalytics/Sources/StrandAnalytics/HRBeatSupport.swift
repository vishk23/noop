import Foundation
import WhoopProtocol

/// Beat support for a WHOOP 4.0 heart-rate second (#84).
///
/// A WHOOP 4.0 v24 history record often carries an HR value with no R-R beats behind it, mostly when the
/// strap sits loosely (a wrist in motion). Those seconds read high: on one strap and wearer, seconds with
/// under 0.1 beats per record in ±30 s had median HR 86 (p90 113); seconds with ≥ 0.5 had median 61 (p90 73).
/// A resting, poor-contact afternoon (an Apple Watch read 66–76 bpm) scored Effort 23.1 and two detected
/// 149-minute workouts from them, with 77 % of their HR seconds beatless.
///
/// This works the support out at analysis time from the stored R-R stream, so it needs no schema change and
/// applies to days already stored. Seconds without support stay in the database and in every chart; they
/// are only kept out of Effort, daytime stress and workout detection, and a long run of them closes a
/// detected workout instead of being bridged as a sensor dropout.
///
/// The constants come from ONE WHOOP 4.0 (firmware 41.17.6.0) and one wearer, checked against an Apple Watch
/// on one afternoon. They are named so more owners' data can move them.
public enum HRBeatSupport {

    /// Half-width of the window, in seconds, over which beats are counted around each HR second.
    public static let windowS = 30

    /// A second is supported when the window holds at least this many R-R intervals per HR second in it.
    public static let minBeatsPerHRSecond = 0.1

    /// A run of unsupported seconds at least this long (first to last timestamp) is a BREAK: missing data that
    /// closes a detected workout. Shorter runs are only left out, like any brief dropout.
    public static let minBreakS = 60

    /// Two unsupported seconds further apart than this belong to different runs, so an uncaptured gap (strap
    /// off, no record) never counts toward a break. On one strap's history 99.97 % of consecutive records are
    /// 1 s apart and gaps of 2-30 s are nearly absent, so 5 s keeps a beatless stretch whole and splits at any
    /// real gap.
    public static let maxRunGapS = 5

    /// How far either side of a read a caller looks to decide whether a source records beats at all. A read as
    /// narrow as one session (±`windowS`) holds no R-R when the session is entirely beatless, which is exactly
    /// the case to gate, so "no beats in the read" cannot by itself mean "this source keeps its HR".
    public static let beatContextS = 86_400

    /// Only WHOOP 4.0 is gated, and only once the gate is switched on (`isEnabled`). WHOOP 5.0/MG beat reporting
    /// was not measured, and an Oura ring or Polar strap reports R-R on a different cadence altogether.
    public static func applies(to family: DeviceFamily?) -> Bool { isEnabled && family == .whoop4 }

    /// Off by default (#111). A WHOOP 4.0 stops reporting R-R as soon as the wearer moves, so the gate removed
    /// exactly the seconds that carry a workout's load: a wearer's day Effort fell from 15.2 to about 0 on a
    /// day with two hours of exercise while the workouts kept theirs. "No beats" cannot tell a loose strap at
    /// rest from a strap in motion, and the constants come from one strap, one wearer and one afternoon, so by
    /// the rule for signals derived from raw sensor data the gate stays out of Effort, stress and workout
    /// detection until it is validated on rest and exercise of more than one wearer. Code that opts in
    /// (tests, a future Lab switch) sets it with `setEnabled(_:)`.
    public static var isEnabled: Bool { enabledFlag.value }

    /// Switch the gate on or off for the whole process.
    public static func setEnabled(_ on: Bool) { enabledFlag.set(on) }

    private static let enabledFlag = Flag()

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var value: Bool { lock.lock(); defer { lock.unlock() }; return on }
        func set(_ v: Bool) { lock.lock(); on = v; lock.unlock() }
    }

    /// True for each sample of `hr` (sorted by `ts`) that lacks beat support. All false when the source records
    /// no beats: a source or a day without stored beats keeps all of its HR rather than losing it.
    /// `beatsRecorded` says whether it does; nil reads it from `rr` itself, which is right for a whole-day read.
    /// A caller reading a narrow window passes what it found over `beatContextS`.
    public static func unsupportedMask(hr: [HRSample], rr: [RRInterval], beatsRecorded: Bool? = nil) -> [Bool] {
        guard !hr.isEmpty, beatsRecorded ?? !rr.isEmpty else { return [Bool](repeating: false, count: hr.count) }
        let rrTs = rr.map { $0.ts }.sorted()
        var mask = [Bool](repeating: false, count: hr.count)
        // Two pointers per stream over the sorted timestamps: O(n + m) for a day of ~86,000 seconds.
        var hrLo = 0, hrHi = 0, rrLo = 0, rrHi = 0
        for (i, s) in hr.enumerated() {
            let lo = s.ts - windowS, hi = s.ts + windowS
            while hrLo < hr.count && hr[hrLo].ts < lo { hrLo += 1 }
            if hrHi < hrLo { hrHi = hrLo }
            while hrHi < hr.count && hr[hrHi].ts <= hi { hrHi += 1 }
            while rrLo < rrTs.count && rrTs[rrLo] < lo { rrLo += 1 }
            if rrHi < rrLo { rrHi = rrLo }
            while rrHi < rrTs.count && rrTs[rrHi] <= hi { rrHi += 1 }
            let hrSeconds = hrHi - hrLo   // ≥ 1: the window always holds `s` itself
            mask[i] = Double(rrHi - rrLo) < minBeatsPerHRSecond * Double(hrSeconds)
        }
        return mask
    }

    /// The day's HR with its unsupported seconds left out, plus the breaks a workout must not span.
    public struct Gated: Equatable {
        public let hr: [HRSample]
        /// Runs of unsupported seconds lasting `minBreakS` or more, as `[first ts, last ts]`, ascending.
        public let breaks: [ClosedRange<Int>]
        public let unsupportedCount: Int
    }

    /// Gate `hr` for `family`. Gate off, not WHOOP 4.0, or no stored beats: `hr` unchanged and no breaks.
    /// Two unsupported seconds belong to the same run when no supported second lies between them and they are
    /// at most `maxRunGapS` apart.
    public static func gate(hr: [HRSample], rr: [RRInterval], family: DeviceFamily?,
                            beatsRecorded: Bool? = nil) -> Gated {
        guard applies(to: family) else { return Gated(hr: hr, breaks: [], unsupportedCount: 0) }
        let sorted = sortedByTs(hr)
        let mask = unsupportedMask(hr: sorted, rr: rr, beatsRecorded: beatsRecorded)
        var kept: [HRSample] = []
        kept.reserveCapacity(sorted.count)
        var breaks: [ClosedRange<Int>] = []
        var runStart: Int? = nil, runEnd = 0, count = 0
        func closeRun() {
            if let s = runStart, runEnd - s >= minBreakS { breaks.append(s...runEnd) }
            runStart = nil
        }
        for (s, bad) in zip(sorted, mask) {
            if bad {
                count += 1
                if runStart != nil, s.ts - runEnd > maxRunGapS { closeRun() }
                if runStart == nil { runStart = s.ts }
                runEnd = s.ts
            } else {
                closeRun()
                kept.append(s)
            }
        }
        closeRun()
        return Gated(hr: kept, breaks: breaks, unsupportedCount: count)
    }

    /// One source of a multi-source HR read: its own HR, its own R-R, and its own family.
    public struct Source {
        public let hr: [HRSample]
        public let rr: [RRInterval]
        public let family: DeviceFamily?
        /// Whether the source records beats at all (see `unsupportedMask`); nil reads it from `rr`.
        public let beatsRecorded: Bool?
        public init(hr: [HRSample], rr: [RRInterval], family: DeviceFamily?, beatsRecorded: Bool? = nil) {
            self.hr = hr
            self.rr = rr
            self.family = family
            self.beatsRecorded = beatsRecorded
        }
    }

    /// The HR union over `sources` (in precedence order) with each source gated by its OWN beats and family,
    /// sorted by `ts`. A source's R-R never decides another source's seconds, so imported HR without R-R keeps
    /// every second even on a day a WHOOP 4.0 contributes beats.
    ///
    /// Precedence is the ungated union's: the first source holding a timestamp owns it. When the owner drops
    /// a beatless second, a later source's reading at that second is used if it is a DIFFERENT reading (an
    /// independent measurement, gated by its own source), and left out if it has the same bpm (the same
    /// reading banked under a second id).
    public static func gateUnion(_ sources: [Source]) -> [HRSample] {
        var kept: [Int: HRSample] = [:]
        var dropped: [Int: Set<Int>] = [:]   // ts -> bpm values an earlier source dropped there
        for source in sources {
            // Gate against the source's full HR, so its window counts match a single-source read.
            let hr = sortedByTs(source.hr)
            let mask = applies(to: source.family)
                ? unsupportedMask(hr: hr, rr: source.rr, beatsRecorded: source.beatsRecorded)
                : [Bool](repeating: false, count: hr.count)
            var seen = Set<Int>()
            for (s, bad) in zip(hr, mask) where seen.insert(s.ts).inserted && kept[s.ts] == nil {
                if dropped[s.ts]?.contains(s.bpm) == true { continue }
                if bad { dropped[s.ts, default: []].insert(s.bpm) } else { kept[s.ts] = s }
            }
        }
        return kept.values.sorted { $0.ts < $1.ts }
    }

    private static func sortedByTs(_ hr: [HRSample]) -> [HRSample] {
        zip(hr.indices, hr).allSatisfy { $0.0 == 0 || hr[$0.0 - 1].ts <= $0.1.ts } ? hr : hr.sorted { $0.ts < $1.ts }
    }

    /// Whether any break overlaps `[from, to]` (inclusive). `breaks` ascending and non-overlapping.
    static func breakOverlaps(_ breaks: [ClosedRange<Int>], from: Int, to: Int) -> Bool {
        guard !breaks.isEmpty, from <= to else { return false }
        // First break whose end is ≥ from (binary search), then check it starts ≤ to.
        var lo = 0, hi = breaks.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if breaks[mid].upperBound < from { lo = mid + 1 } else { hi = mid }
        }
        return lo < breaks.count && breaks[lo].lowerBound <= to
    }

    /// End of the last break that ends before `ts`, or nil.
    static func lastBreakEnd(before ts: Int, in breaks: [ClosedRange<Int>]) -> Int? {
        var lo = 0, hi = breaks.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if breaks[mid].upperBound < ts { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? breaks[lo - 1].upperBound : nil
    }
}
