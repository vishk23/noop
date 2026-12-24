import Foundation
import StrandTraining
import WhoopStore

// MARK: - What the wearer said about their own training, as the coach reads it
//
// Three answers NOOP asks for and stores, which the coach could not read before: how hard a whole session felt
// (session RPE, 1 to 10, `trainingSessionRating`), how a muscle feels now (0 fresh to 3 still wrecked,
// `muscleRecoveryFeedback`) and "this joint hurts" on an exercise (`ExerciseSwap` reports). All are the wearer's own
// words, not a derived value, so the coach quotes them as such and never re-scores them. Pure: the app reads the
// rows and passes them in.

public enum CoachSelfReports {

    /// One whole-session rating, as stored: the workout start it belongs to, the rating and when it was given.
    public struct SessionRating: Equatable, Sendable {
        public let startTs: Int
        public let rpe: Double
        public let ratedAtTs: Int?

        public init(startTs: Int, rpe: Double, ratedAtTs: Int?) {
            self.startTs = startTs
            self.rpe = rpe
            self.ratedAtTs = ratedAtTs
        }
    }

    /// How far a rating's start may sit from a workout's start and still belong to it. A rating is stored against
    /// the start the rating card saw; a later merge of two sources can move the listed start by a minute or two.
    public static let ratingMatchToleranceS = 180

    /// The wearer's rating of the workout that started at `workoutStartTs`, or nil. An exact start wins; otherwise
    /// the nearest rating within `ratingMatchToleranceS`; between equals, the one given last.
    ///
    /// `workoutStarts` are the starts of every workout being quoted beside this one. A rating belongs only to the
    /// workout nearest its own start (the earlier one when two are equally near), so two sessions a minute or two
    /// apart never both carry the one rating.
    public static func rating(forWorkoutStart workoutStartTs: Int, in ratings: [SessionRating],
                              workoutStarts: [Int] = []) -> SessionRating? {
        let near = ratings.filter {
            $0.rpe.isFinite && abs($0.startTs - workoutStartTs) <= ratingMatchToleranceS
                && nearestStart(to: $0.startTs, among: workoutStarts + [workoutStartTs]) == workoutStartTs
        }
        return near.min { left, right in
            let l = abs(left.startTs - workoutStartTs), r = abs(right.startTs - workoutStartTs)
            if l != r { return l < r }
            return (left.ratedAtTs ?? left.startTs) > (right.ratedAtTs ?? right.startTs)
        }
    }

    /// The start nearest `ts`; between two equally near, the earlier.
    static func nearestStart(to ts: Int, among starts: [Int]) -> Int? {
        starts.min { left, right in
            let l = abs(left - ts), r = abs(right - ts)
            return l == r ? left < right : l < r
        }
    }

    /// The rating as the workout line quotes it.
    public static func ratingPhrase(_ rating: SessionRating) -> String {
        let value = rating.rpe.rounded() == rating.rpe ? String(Int(rating.rpe)) : String(format: "%.1f", rating.rpe)
        return "the user rated it \(value)/10"
    }

    /// The feeling scale's words, in the order the app stores them.
    public static func feelingWord(_ feeling: Int) -> String? {
        switch feeling {
        case 0: return "fresh"
        case 1: return "slightly tired"
        case 2: return "clearly tired"
        case 3: return "still wrecked"
        default: return nil
        }
    }

    /// A muscle group's name in plain English ("upper back" for `upper_back`).
    public static func muscleName(_ group: HevyMuscleGroup) -> String {
        group.rawValue.replacingOccurrences(of: "_", with: " ")
    }

    /// The latest answer per muscle within `windowDays` before `now`, freshest first, as one line each:
    /// "chest: clearly tired (2 days ago)". Answers with an unknown feeling, or for `other`, are skipped; ties on
    /// time keep the later row, the order the store returns answers in.
    public static func muscleFeelLines(_ answers: [MuscleRecoveryFeedback], now: Int, windowDays: Int = 14,
                                       timeZone: TimeZone = .current) -> [String] {
        let from = now - max(1, windowDays) * 86_400
        var latest: [HevyMuscleGroup: MuscleRecoveryFeedback] = [:]
        for answer in answers where answer.ts >= from && answer.ts <= now && answer.muscleGroup != .other {
            guard feelingWord(answer.feeling) != nil else { continue }
            if let held = latest[answer.muscleGroup], held.ts > answer.ts { continue }
            latest[answer.muscleGroup] = answer
        }
        return latest.values
            .sorted { left, right in
                left.ts == right.ts ? muscleName(left.muscleGroup) < muscleName(right.muscleGroup) : left.ts > right.ts
            }
            .compactMap { answer in
                guard let word = feelingWord(answer.feeling) else { return nil }
                // Local calendar days, as the wearer counts them: last night at 23:00 is "1 day ago" at 08:00.
                let days = max(0, CoachDataInventory.daysBetween(CoachDataInventory.dayKey(answer.ts, timeZone: timeZone),
                                                                 CoachDataInventory.dayKey(now, timeZone: timeZone)) ?? 0)
                let ago = days == 0 ? "today" : (days == 1 ? "1 day ago" : "\(days) days ago")
                return "\(muscleName(answer.muscleGroup)): \(word) (\(ago))"
            }
    }

    /// How far back the coach reads joint-pain reports: the days the app keeps a reported exercise out of its
    /// swap suggestions. The strength history and the data overview both count within this one window, so the
    /// overview never promises a report the read tool will not show. (The app stores reports longer, 60 days,
    /// only so a repeat can be recognised.)
    public static let jointPainWindowDays = ExerciseSwap.holdDays

    /// The reports from the last `jointPainWindowDays` up to `today`, in their stored order.
    public static func jointPainReportsInWindow(_ reports: [ExerciseSwap.PainReport],
                                                today: String) -> [ExerciseSwap.PainReport] {
        reports.filter { report in
            guard let age = CoachDataInventory.daysBetween(report.day, today) else { return false }
            return age >= 0 && age < jointPainWindowDays
        }
    }

    /// The joint-pain reports within `jointPainWindowDays` up to `today`, one line per exercise, most recent first:
    /// "Barbell Bench Press: 2 reports, latest 2026-12-06, more than once within two weeks". `titles` maps an exercise id to
    /// its name in the training library; an unknown id is named by its words rather than dropped.
    public static func jointPainLines(_ reports: [ExerciseSwap.PainReport], titles: [String: String],
                                      today: String) -> [String] {
        var byExercise: [String: [String]] = [:]
        for report in jointPainReportsInWindow(reports, today: today) {
            byExercise[report.exerciseId, default: []].append(report.day)
        }
        let latestFirst: [(id: String, days: [String])] = byExercise
            .map { (id: $0.key, days: $0.value.sorted()) }
            .sorted { left, right in
                let l = left.days.last ?? "", r = right.days.last ?? ""
                return l == r ? left.id < right.id : l > r
            }
        var lines: [String] = []
        for entry in latestFirst {
            let name: String = titles[entry.id] ?? entry.id.replacingOccurrences(of: "_", with: " ")
            let count: String = entry.days.count == 1 ? "1 report" : "\(entry.days.count) reports"
            let again: String = entry.days.count >= 2 ? ", more than once within two weeks" : ""
            let latest: String = entry.days.last ?? ""
            lines.append("\(name): \(count), latest \(latest)\(again)")
        }
        return lines
    }

    /// The joint-pain block the strength history carries, or nil without a report in the window.
    public static func jointPainBlock(_ reports: [ExerciseSwap.PainReport], titles: [String: String],
                                      today: String) -> String? {
        let lines = jointPainLines(reports, titles: titles, today: today)
        guard !lines.isEmpty else { return nil }
        return (["EXERCISES THE USER SAID HURT A JOINT (their own reports, last \(jointPainWindowDays) days; the app "
                 + "keeps these out of its swap suggestions. Do not prescribe them without asking, do not diagnose, "
                 + "and suggest having a repeated report looked at):"]
                + lines.map { "  • " + $0 })
            .joined(separator: "\n")
    }

    /// The block the strength history carries, or nil when the wearer gave no answer in the window.
    public static func muscleFeelBlock(_ answers: [MuscleRecoveryFeedback], now: Int, windowDays: Int = 14,
                                       timeZone: TimeZone = .current) -> String? {
        let lines = muscleFeelLines(answers, now: now, windowDays: windowDays, timeZone: timeZone)
        guard !lines.isEmpty else { return nil }
        return (["HOW THE USER SAID THEIR MUSCLES FEEL (their own answers, latest per muscle, last \(windowDays) days; "
                 + "0 fresh to 3 still wrecked; quote them as the user's words, never re-score them):"]
                + lines.map { "  • " + $0 })
            .joined(separator: "\n")
    }
}
