import Foundation
import StrandAnalytics
import WhoopStore

/// The first day of each Training Load lane's history as the store holds it (Training Load plan §9.3 Q10). The
/// learning phase counts its 28 days from here, never from the first day of whatever window a screen happened to
/// read, so two screens reading different lookbacks give the same reading.
public struct LaneHistoryStart: Equatable, Sendable {
    public let strength: String?
    public let cardio: String?

    public init(strength: String?, cardio: String?) {
        self.strength = strength
        self.cardio = cardio
    }

    public static let unknown = LaneHistoryStart(strength: nil, cardio: nil)

    /// Workout rows read to find the first cardio one; a history whose first this many rows are all strength takes
    /// its first row's day, a few days early at most.
    static let cardioScanRows = 500
}

extension StoreReader {
    /// The day each lane's history begins: the first strength workout (Hevy, NOOP-logged or a strength workout row)
    /// and the first cardio workout row of any source, as local days.
    public func laneHistoryStart(tzOffsetSeconds: Int) async -> LaneHistoryStart {
        let rows = (try? await store.earliestWorkoutStarts(limit: LaneHistoryStart.cardioScanRows)) ?? []
        let firstCardio = rows.first { CardioModality.of(sport: $0.sport).isCardio } ?? rows.first
        let firstStrengthRow = rows.first { CardioModality.of(sport: $0.sport) == .strength }?.startTs
        let lifted = (try? await store.firstStrengthWorkoutStartTs()) ?? nil
        let strength = [lifted, firstStrengthRow].compactMap { $0 }.min()
        func day(_ ts: Int?) -> String? { ts.map { AnalyticsEngine.dayString($0, offsetSec: tzOffsetSeconds) } }
        return LaneHistoryStart(strength: day(strength), cardio: day(firstCardio?.startTs))
    }
}
