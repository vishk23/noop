import Foundation

// CycleShiftRule.swift — the night a cycle's temperature rose, the ONE resolver every reader of "the shift" uses:
// the cycle page's rise day, the phase boundary, the luteal comparison, the fertile-days history, the training
// pattern and the illness reading's luteal offset (decision 2026-12-10, docs/fork/decisions.md).
//
// The rule is "three over six", the classic thermal-shift rule from fertility awareness: the shift is the first
// night j after the period on which the nights j, j+1 and j+2 EACH carry a fused luteal index
// (`CyclePhaseEngine.fusedIndex`) above the highest index of the six nights before j, with at least four of those
// six present. A single warm night never opens a rise. A night without a reading inside the three is skipped (the
// three are j and the next two nights that hold one, within five nights), as a missing temperature is in the
// classic rule.
//
// Why not the engine's rising edges (`CyclePhaseEngine.Result.shiftMarkers`): those flag every single night half a
// spread above the median. With a known cycle injected into a real wearer's nightly wrist noise, taking the first
// such edge after the period put the shift more than two days early in 53 to 73 % of cycles and reported a rise in
// 68 of 69 runs that had none; three over six was early in 4 to 7 % and found a false rise in 17 of 69, at the price
// of saying "no rise yet" more often (docs/fork/research/oura-algorithms-comparison.md, last section).
//
// Awareness only, pure and deterministic; days are "yyyy-MM-dd" keys counted on the UTC calendar.
public enum CycleShiftRule {

    /// The nights that must each clear the bar, the shift night first.
    public static let riseNights = 3
    /// The nights before the candidate whose highest index is the bar.
    public static let lookbackNights = 6
    /// How many of those nights must hold a value for the bar to count.
    public static let minLookbackPresent = 4

    /// The calendar nights the three rise nights may span, the shift night first. A night without a reading is
    /// skipped, as a missing temperature is in the classic rule, so one lost night inside a rise does not hide the
    /// whole rise (its plateau would otherwise sit in every later candidate's six); at most two may be missing.
    public static let riseSpanNights = 5

    /// The index of the shift night in `fused`, or nil.
    ///
    /// - Parameters:
    ///   - fused: one entry per calendar night, oldest first, nil where the night holds no index.
    ///   - first: the earliest index the shift may sit on (the first night after the period).
    ///   - end: one past the last index the three rise nights may use (the next cycle's first night); nil for the
    ///     end of the series.
    public static func shiftIndex(fused: [Double?], from first: Int, before end: Int? = nil) -> Int? {
        let limit = min(end ?? fused.count, fused.count)
        var j = max(first, 0)
        while j < limit {
            if clears(fused, at: j, limit: limit) { return j }
            j += 1
        }
        return nil
    }

    /// Whether night `j` and the next two nights holding a reading (within `riseSpanNights`, before `limit`) each
    /// clear the highest of the six calendar nights before `j`, at least four of which hold a reading.
    static func clears(_ fused: [Double?], at j: Int, limit: Int) -> Bool {
        guard fused[j] != nil else { return false }
        let window = (max(0, j - lookbackNights)..<j).compactMap { fused[$0] }
        guard window.count >= minLookbackPresent, let bar = window.max() else { return false }
        let rise = (j..<min(j + riseSpanNights, limit)).compactMap { fused[$0] }.prefix(riseNights)
        return rise.count == riseNights && rise.allSatisfy { $0 > bar }
    }

    /// The shift night of one cycle, as a day key, or nil while no rise has shown.
    ///
    /// - Parameters:
    ///   - nights: the fused nightly index (`CyclePhaseEngine.Result.nights`), oldest first; missing calendar days
    ///     may be absent or nil.
    ///   - cycleStart: the cycle's first day (cycle day 1), a logged period start.
    ///   - periodLength: the period's days; the shift is looked for from the day after it.
    ///   - cycleEnd: the next cycle's first day, exclusive; nil for the cycle still running (then every night up
    ///     to the newest counts).
    public static func shiftDay(nights: [CyclePhaseEngine.FusedNight], cycleStart: String, periodLength: Int,
                                cycleEnd: String? = nil) -> String? {
        guard !nights.isEmpty,
              let origin = CyclePhaseEngine.shiftDay(cycleStart, by: -lookbackNights),
              let newest = nights.map(\.day).max() else { return nil }
        let lastDay: String
        if let cycleEnd {
            guard let beforeEnd = CyclePhaseEngine.shiftDay(cycleEnd, by: -1) else { return nil }
            lastDay = min(newest, beforeEnd)
        } else {
            lastDay = newest
        }
        guard let span = CyclePhaseEngine.daysBetween(origin, lastDay), span >= 0 else { return nil }
        var byDay: [String: Double] = [:]
        for n in nights { if let v = n.value { byDay[n.day] = v } }
        // Calendar-aligned from six nights before the start, so the bar of an early candidate is never cut short.
        let days = (0...span).compactMap { CyclePhaseEngine.shiftDay(origin, by: $0) }
        let fused = days.map { byDay[$0] }
        // Cycle day 1 sits at index `lookbackNights`; the first candidate is the day after the period.
        let first = lookbackNights + max(periodLength, 0)
        return shiftIndex(fused: fused, from: first).map { days[$0] }
    }

    /// The shift as a cycle day (1 = the first day of the period) for the cycle still running, counting only the
    /// nights up to `today`; nil while no rise has shown.
    public static func shiftCycleDay(nights: [CyclePhaseEngine.FusedNight], cycleStart: String, periodLength: Int,
                                     today: String) -> Int? {
        let upToToday = nights.filter { $0.day <= today }
        guard let day = shiftDay(nights: upToToday, cycleStart: cycleStart, periodLength: periodLength),
              let offset = CyclePhaseEngine.daysBetween(cycleStart, day) else { return nil }
        return offset + 1
    }
}
