import Foundation
import StrandAnalytics
import WhoopStore

/// Stores an answer to "How was yesterday?" (Q72) on both platforms: the effort as the session's own rating (one
/// rating per session, as the rating tap stored it) and the soreness by day (`YesterdayCheck`).
enum YesterdayAnswer {
    static func effort(store: WhoopStore, _ effort: YesterdayCheck.Effort, startTs: Int, sport: String,
                       sessionId: String?, now: Int = Int(Date().timeIntervalSince1970)) async -> Bool {
        await SessionRPEEntry.record(store: store, rpe: effort.rpe, startTs: startTs, sport: sport, sessionId: sessionId,
                                     ratedAtTs: now)
    }

    static func soreness(_ s: YesterdayCheck.Soreness, today: String, defaults: UserDefaults = .standard) {
        YesterdayCheck.record(s, day: today, defaults: defaults)
    }
}
