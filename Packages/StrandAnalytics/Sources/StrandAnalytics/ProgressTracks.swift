import Foundation
import WhoopStore

// Analysis migration required: no. A reading of stored sessions; nothing here is stored.

/// What one progress track draws.
public enum ProgressMeasure: String, Equatable, Sendable {
    /// Estimated one-rep max of the session's best set, kilograms.
    case oneRepMaxKg
    /// Repetitions of the best set of a bodyweight movement.
    case repetitions
    /// Heartbeats per kilometre; fewer is better.
    case beatsPerKm
    /// Minutes of the session. Says nothing about being better or worse.
    case minutes

    public var lowerIsBetter: Bool { self == .beatsPerKm }
}

/// Which way a track has been moving lately.
public enum ProgressDirection: String, Equatable, Sendable {
    case better, worse
    /// Enough sessions, but they do not agree on a direction.
    case unclear
    /// Too few comparable sessions lately.
    case tooFew
    /// The measure carries no verdict.
    case none
}

public struct ProgressPoint: Equatable, Sendable {
    public let day: String
    public let startTs: Int
    public let value: Double

    public init(day: String, startTs: Int, value: Double) {
        self.day = day
        self.startTs = startTs
        self.value = value
    }
}

/// One lift's or one sport's progress over time.
public struct ProgressTrack: Equatable, Sendable, Identifiable {
    public enum Subject: Equatable, Sendable {
        case lift(templateId: String)
        case sport(label: String, modality: CardioModality)
    }

    /// Stable across visits, for storing the wearer's choice.
    public let id: String
    public let subject: Subject
    public let measure: ProgressMeasure
    /// Oldest first.
    public let points: [ProgressPoint]
    public let direction: ProgressDirection
    /// Lifts: the weekly change in the measure's unit. Nil without a line.
    public let weeklyChange: Double?
    /// Sports: the change over the last eight weeks in percent, negative being fewer heartbeats. Nil without a line.
    public let changePercent: Double?
    /// Sessions in the last eight weeks.
    public let recentSessions: Int

    public var isLift: Bool { if case .lift = subject { return true } else { return false } }

    /// The best point, or the longest session where there is no better or worse. The earliest one on a tie.
    public var best: ProgressPoint? {
        points.reduce(nil) { best, point in
            guard let best else { return point }
            return (measure.lowerIsBetter ? point.value < best.value : point.value > best.value) ? point : best
        }
    }
}

/// Every lift and sport the wearer trains as a progress track, and which of them to show first.
public enum ProgressTracks {
    /// How many are shown before "All".
    public static let shownLimit = 4
    /// Tracks without a session in this many days are left out.
    public static let activeDays = 180

    public static func build(workouts: [HevyWorkout], templates: [String: HevyExerciseTemplate],
                             sessions: [CardioSessionMetrics], through day: String,
                             tzOffsetSeconds: Int = 0) -> [ProgressTrack] {
        let activeFrom = WeeklyDigestEngine.addDays(day, -(activeDays - 1))
        let recentFrom = WeeklyDigestEngine.addDays(day, -(TrainingStatusModel.vo2maxWindowDays - 1))

        // The same reading the verdicts use, so a lift cannot rise here and fall there.
        let response = TrainingStatusModel.strengthResponse(workouts: workouts, templates: templates, through: day,
                                                            tzOffsetSeconds: tzOffsetSeconds)
        let lines = Dictionary(response.lifts.map { ($0.templateId, $0) }, uniquingKeysWith: { a, _ in a })
        var workoutsByLift: [String: [HevyWorkout]] = [:]
        for workout in workouts where AnalyticsEngine.dayString(workout.startTs, offsetSec: tzOffsetSeconds) <= day {
            for id in Set(workout.exercises.compactMap(\.templateId)) { workoutsByLift[id, default: []].append(workout) }
        }
        var tracks: [ProgressTrack] = []
        for (id, own) in workoutsByLift {
            let history = StrengthSession.exerciseHistory(templateId: id, workouts: own, templates: templates,
                                                          tzOffsetSeconds: tzOffsetSeconds)
            let line = lines[id]
            let weighted = history.compactMap { p in p.bestE1RMKg.map { ProgressPoint(day: p.day, startTs: p.startTs, value: $0) } }
            let reps = TrainingStatusModel.bodyweightBestReps(templateId: id, workouts: own)
            let bodyweight = line?.isBodyweight ?? weighted.isEmpty
            let points = (bodyweight
                ? history.compactMap { p in reps[p.startTs].map { ProgressPoint(day: p.day, startTs: p.startTs, value: $0) } }
                : weighted).sorted { $0.startTs < $1.startTs }
            guard let last = points.last, last.day >= activeFrom else { continue }
            let direction: ProgressDirection
            switch line?.direction {
            case .rising: direction = .better
            case .falling: direction = .worse
            case .unclear: direction = .unclear
            case .unknown, nil: direction = .tooFew
            }
            tracks.append(ProgressTrack(id: "lift:" + id, subject: .lift(templateId: id),
                                        measure: bodyweight ? .repetitions : .oneRepMaxKg, points: points,
                                        direction: direction, weeklyChange: line?.slopePerWeekKg, changePercent: nil,
                                        recentSessions: points.filter { $0.day >= recentFrom }.count))
        }

        let bySport = Dictionary(grouping: sessions.filter { $0.day <= day && $0.modality.isCardio }) { $0.sport.lowercased() }
        for (key, own) in bySport {
            let sorted = own.sorted { $0.startTs < $1.startTs }
            guard let last = sorted.last, last.day >= activeFrom else { continue }
            let reading = CardioEvidence.heartRateEfficiency(sport: key, sessions: sorted, through: day)
            let beats = sorted.compactMap { s in s.beatsPerKm.map { ProgressPoint(day: s.day, startTs: s.startTs, value: $0) } }
            let compares = CardioEvidence.enduranceModalities.contains(last.modality) && !beats.isEmpty
            let points = compares ? beats : sorted.map { ProgressPoint(day: $0.day, startTs: $0.startTs, value: $0.minutes) }
            let direction: ProgressDirection
            switch (compares, reading?.direction) {
            case (false, _): direction = .none
            case (_, .improving): direction = .better
            case (_, .worsening): direction = .worse
            case (_, .unclear): direction = .unclear
            case (_, .unknown), (_, nil): direction = .tooFew
            }
            tracks.append(ProgressTrack(id: "sport:" + key, subject: .sport(label: last.sport, modality: last.modality),
                                        measure: compares ? .beatsPerKm : .minutes, points: points, direction: direction,
                                        weeklyChange: nil, changePercent: compares ? reading?.changePercent : nil,
                                        recentSessions: sorted.filter { $0.day >= recentFrom }.count))
        }
        return tracks.sorted { ($0.recentSessions, $1.id) > ($1.recentSessions, $0.id) }
    }

    /// The tracks to show: the stored choice in its own order as far as it still exists, else lifts and sports in
    /// turn, the most trained first. Lifts alone would always win by count, since one workout holds several.
    public static func shown(_ tracks: [ProgressTrack], stored: [String]) -> [ProgressTrack] {
        let chosen = stored.compactMap { id in tracks.first { $0.id == id } }
        guard chosen.isEmpty else { return Array(chosen.prefix(shownLimit)) }
        let lifts = tracks.filter(\.isLift), sports = tracks.filter { !$0.isLift }
        var result: [ProgressTrack] = []
        for index in 0..<max(lifts.count, sports.count) where result.count < shownLimit {
            if index < lifts.count { result.append(lifts[index]) }
            if index < sports.count, result.count < shownLimit { result.append(sports[index]) }
        }
        return result
    }

    /// The stored choice after the wearer tapped `id`. Never empty, since empty means automatic, and never past the limit.
    public static func toggled(_ id: String, shown: [String]) -> [String] {
        if shown.contains(id) { return shown.count > 1 ? shown.filter { $0 != id } : shown }
        return shown.count < shownLimit ? shown + [id] : shown
    }
}
