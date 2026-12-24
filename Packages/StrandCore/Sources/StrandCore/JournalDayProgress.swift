import Foundation

/// The figures the journal page shows above its questions: how many of the shown items a day has
/// answered, how many days in a row carry an answer, and which answers the day before can fill in.
/// Pure and shared, so both platforms count the same way.
public enum JournalDayProgress {
    /// Share of `tracked` questions answered on one day, 0...1. A question counts once whether it was
    /// answered yes, no or with a number.
    public static func fraction(answered: Set<String>, tracked: [String]) -> Double {
        guard !tracked.isEmpty else { return 0 }
        let done = tracked.filter { answered.contains($0) }.count
        return Double(done) / Double(tracked.count)
    }

    /// Days in a row with at least one answer, counted back from `today`. A today without answers yet
    /// does not break the run: it is counted from yesterday, so the morning before logging still shows it.
    public static func streak(answeredDays: Set<String>, today: String) -> Int {
        var cursor = answeredDays.contains(today) ? today : shift(today, by: -1)
        var run = 0
        while let day = cursor, answeredDays.contains(day) {
            run += 1
            cursor = shift(day, by: -1)
            if run > 3660 { break }
        }
        return run
    }

    /// What "same as the day before" writes: every tracked question still open on the shown day that
    /// the day before answered, with that answer. Numbers carry over as numbers, yes and no as yes and no.
    public struct Fill: Equatable, Sendable {
        public var answers: [String: Bool]
        public var numbers: [String: Double]
        public var count: Int { answers.count + numbers.count }
    }

    public static func fillFromDayBefore(tracked: [String],
                                         dayAnswers: [String: Bool], dayNumbers: [String: Double],
                                         previousAnswers: [String: Bool], previousNumbers: [String: Double]) -> Fill {
        var fill = Fill(answers: [:], numbers: [:])
        for q in tracked where dayAnswers[q] == nil && dayNumbers[q] == nil {
            if let n = previousNumbers[q] {
                fill.numbers[q] = n
            } else if let a = previousAnswers[q] {
                fill.answers[q] = a
            }
        }
        return fill
    }

    /// `yyyy-MM-dd` moved by whole days on the fixed calendar the keys are written with.
    public static func shift(_ day: String, by days: Int) -> String? {
        guard let date = StoreReader.localDay(fromKey: day),
              let moved = Calendar(identifier: .gregorian).date(byAdding: .day, value: days, to: date)
        else { return nil }
        return StoreReader.localDayKey(moved)
    }
}
