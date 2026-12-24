import Foundation
import GRDB

extension WhoopStore {
    /// The start of the earliest strength workout the store holds: a Hevy workout or a NOOP-logged one. The strength
    /// lane's history begins there, however short the window a screen reads (Training Load plan Q10).
    public func firstStrengthWorkoutStartTs() async throws -> Int? {
        try syncRead { db in
            let hevy = try Int.fetchOne(db, sql: "SELECT MIN(startTs) FROM hevyWorkout")
            let native = try Int.fetchOne(db, sql: "SELECT MIN(startedAtTs) FROM trainingWorkoutNative")
            return [hevy, native].compactMap { $0 }.min()
        }
    }

    /// The start of every workout of any source from `fromTs` up to `toTs` (workout rows, Hevy workouts and
    /// NOOP-logged ones), unsorted: the training days a break is read from (Training Load plan Q73).
    public func trainingStarts(fromTs: Int, toTs: Int) async throws -> [Int] {
        try syncRead { db in
            let args: StatementArguments = [fromTs, toTs]
            return try Int.fetchAll(db, sql: "SELECT startTs FROM workout WHERE startTs >= ? AND startTs < ?",
                                    arguments: args)
                + Int.fetchAll(db, sql: "SELECT startTs FROM hevyWorkout WHERE startTs >= ? AND startTs < ?",
                               arguments: args)
                + Int.fetchAll(db, sql: "SELECT startedAtTs FROM trainingWorkoutNative WHERE startedAtTs >= ? AND startedAtTs < ?",
                               arguments: args)
        }
    }

    /// The earliest workout rows of any source, oldest first, as start and sport only: what the cardio lane needs
    /// to find the day its history begins without reading the history itself.
    public func earliestWorkoutStarts(limit: Int) async throws -> [(startTs: Int, sport: String)] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT startTs, sport FROM workout ORDER BY startTs LIMIT ?",
                             arguments: [max(1, limit)])
                .map { (startTs: $0["startTs"] as Int, sport: $0["sport"] as String) }
        }
    }
}
