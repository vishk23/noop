import Foundation
import StrandAnalytics
import WhoopStore

/// Conservative, local journal→outcome analysis for Coach context.
///
/// A missing journal row is never placed in the "No" group. Each question is evaluated only on days
/// where that exact question has an explicit Yes or No answer. Three short lags are explored, and every
/// question×lag comparison of a window is one family under the app's one significance rule
/// (`SignificanceRule`, Benjamini–Hochberg at q 0.10, Training Load plan Q53); the reported value is the
/// comparison's adjusted p (q-value).
enum CoachJournalPatternAnalyzer {
    struct WindowEvidence: Equatable {
        let identifier: String
        let sentence: String
        let correctedP: Double
        let sampleCount: Int
        /// What was logged, how many days later the Charge was read, and its averages with and without, for a coach
        /// message that names the pattern (`CoachMessagePlan.pattern`).
        var question: String = ""
        var lag: Int = 0
        var meanWith: Double = 0
        var meanWithout: Double = 0
    }

    private struct Candidate {
        let question: String
        let lag: Int
        let effect: BehaviorEffect
        let correctedP: Double
    }

    static func analyze(entries: [JournalEntry],
                        outcomeByDay: [String: Double],
                        outcomeName: String,
                        now: Date = Date()) -> [WindowEvidence] {
        let windows: [(String, Int?)] = [("28 days", 28), ("90 days", 90),
                                         ("365 days", 365), ("all available", nil)]
        return windows.compactMap { identifier, days in
            strongest(entries: entries,
                      outcomeByDay: outcomeByDay,
                      outcomeName: outcomeName,
                      identifier: identifier,
                      days: days,
                      now: now)
        }
    }

    private static func strongest(entries: [JournalEntry],
                                  outcomeByDay: [String: Double],
                                  outcomeName: String,
                                  identifier: String,
                                  days: Int?,
                                  now: Date) -> WindowEvidence? {
        let cutoffDay = days.flatMap {
            Calendar.current.date(byAdding: .day, value: -($0 - 1), to: now)
        }.map(dayKey)
        let relevant = entries.filter { entry in
            cutoffDay.map { entry.day >= $0 } ?? true
        }
        let byQuestion = Dictionary(grouping: relevant, by: \.question)
        var tests: [(question: String, lag: Int, effect: BehaviorEffect)] = []

        for question in byQuestion.keys.sorted() {
            guard let responses = byQuestion[question] else { continue }
            let explicit = Dictionary(responses.map { ($0.day, $0.answeredYes) },
                                      uniquingKeysWith: { _, latest in latest })
            let yesDays = Set(explicit.compactMap { $0.value ? $0.key : nil })
            let noDays = Set(explicit.compactMap { $0.value ? nil : $0.key })
            guard explicit.values.contains(true), explicit.values.contains(false) else { continue }

            for lag in EffectRanker.lagSet {
                var aligned: [String: Double] = [:]
                for day in explicit.keys {
                    guard let outcomeDay = shiftDay(day, by: lag),
                          let value = outcomeByDay[outcomeDay] else { continue }
                    aligned[day] = value
                }
                guard let effect = BehaviorInsights.effect(behaviorDays: yesDays,
                                                           controlDays: noDays,
                                                           outcomeByDay: aligned,
                                                           behavior: question,
                                                           outcome: outcomeName)
                else { continue }
                tests.append((question, lag, effect))
            }
        }
        // One family per window, decided by the one rule; the q-value is what the coach is told.
        let groups = tests.map { min($0.effect.nWith, $0.effect.nWithout) }
        let clear = SignificanceRule.clear(pValues: tests.map(\.effect.pApprox), pairs: groups,
                                           minimum: BehaviorInsights.minGroupForSignificance)
        let eligible = tests.indices.filter { groups[$0] >= BehaviorInsights.minGroupForSignificance }
        let qValues = SignificanceRule.adjusted(eligible.map { tests[$0].effect.pApprox })
        var candidates: [Candidate] = []
        for (k, i) in eligible.enumerated() where clear[i] {
            candidates.append(Candidate(question: tests[i].question, lag: tests[i].lag, effect: tests[i].effect,
                                        correctedP: qValues[k]))
        }

        guard let best = candidates.sorted(by: {
            if abs($0.effect.cohensD) != abs($1.effect.cohensD) {
                return abs($0.effect.cohensD) > abs($1.effect.cohensD)
            }
            if $0.lag != $1.lag { return $0.lag < $1.lag }
            return $0.question < $1.question
        }).first else { return nil }

        let n = best.effect.nWith + best.effect.nWithout
        let confidence = n >= 30 ? "higher personal evidence"
            : (n >= 16 ? "moderate personal evidence" : "limited personal evidence")
        let lagText = best.lag == 0 ? "same day"
            : (best.lag == 1 ? "next day" : "\(best.lag) days later")
        let base = BehaviorInsights.sentence(best.effect)
        let sentence = "\(identifier): \(base) Best alignment: \(lagText); \(confidence), "
            + "n=\(n), multiple-comparison-adjusted p≈\(String(format: "%.3f", best.correctedP)). "
            + "This is an association, not proof of causality."
        return WindowEvidence(identifier: identifier,
                              sentence: sentence,
                              correctedP: best.correctedP,
                              sampleCount: n,
                              question: best.question,
                              lag: best.lag,
                              meanWith: best.effect.meanWith,
                              meanWithout: best.effect.meanWithout)
    }

    private static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func shiftDay(_ day: String, by delta: Int) -> String? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)!
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: day),
              let shifted = formatter.calendar.date(byAdding: .day, value: delta, to: date)
        else { return nil }
        return formatter.string(from: shifted)
    }
}
