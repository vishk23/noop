import Foundation

/// How hard the device may work on the embedding backlog right now, decided from the device's state alone.
///
/// The index used to be worked off in fixed slices (240 rows a night, 64 once a day, 48 when the coach opened),
/// so a backlog of thousands of imported journal answers took weeks and the coach answered from keywords the
/// whole time (2026-10-07: 5,071 of 5,615 rows pending; 2026-12-12: 6,186 of 6,342). The slices are gone: work
/// continues until the queue is empty, and this rule only sets the pace. Pure, so both platforms read the same
/// answer and the tests pin it without a device.
public struct IndexingConditions: Equatable, Sendable {
    /// Thermal pressure as the platform reports it, folded to four steps.
    public enum Thermal: Int, Comparable, Sendable {
        case nominal, fair, serious, critical
        public static func < (lhs: Thermal, rhs: Thermal) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Where the work runs: in a system window granted while charging (the nightly task), inside the open app,
    /// or in a run the wearer started themselves and that may continue behind the app (iOS 26 continued task).
    public enum Context: Sendable, Equatable {
        case chargingWindow
        case foreground
        case userStarted
    }

    public var context: Context
    public var isCharging: Bool
    /// 0…1, or nil when the platform cannot say.
    public var batteryLevel: Double?
    public var isLowPowerMode: Bool
    public var thermal: Thermal

    public init(context: Context, isCharging: Bool, batteryLevel: Double?, isLowPowerMode: Bool, thermal: Thermal) {
        self.context = context
        self.isCharging = isCharging
        self.batteryLevel = batteryLevel
        self.isLowPowerMode = isLowPowerMode
        self.thermal = thermal
    }
}

/// The answer: stop, or run with this many inference threads, this many rows per batch and this pause between
/// batches.
public enum IndexingPace: Equatable, Sendable {
    case stop(Reason)
    case run(threads: Int, batchSize: Int, pauseMilliseconds: Int)

    public enum Reason: String, Sendable, Equatable {
        case lowPowerMode
        case lowBattery
        case tooWarm
    }

    /// Below this battery level, work without a charger stops.
    public static let minimumBatteryOffCharger = 0.30

    public static func decide(_ c: IndexingConditions, processorCount: Int) -> IndexingPace {
        if c.thermal >= .serious { return .stop(.tooWarm) }
        let cores = max(1, processorCount)
        if c.isCharging {
            // On the charger the wearer loses nothing but warmth, so the thermal state is the only brake.
            let threads = c.thermal == .fair ? min(2, cores) : min(4, cores)
            return .run(threads: threads, batchSize: 16, pauseMilliseconds: c.thermal == .fair ? 500 : 0)
        }
        if c.isLowPowerMode { return .stop(.lowPowerMode) }
        if let level = c.batteryLevel, level < minimumBatteryOffCharger { return .stop(.lowBattery) }
        switch c.context {
        case .userStarted:
            // The wearer asked for it: steady, but never the whole processor.
            return .run(threads: min(2, cores), batchSize: 8, pauseMilliseconds: 250)
        case .foreground, .chargingWindow:
            // Off the charger in daily use: one thread, small batches, a pause long enough that the app stays
            // smooth and the phone does not warm up.
            return .run(threads: 1, batchSize: 4, pauseMilliseconds: 1_500)
        }
    }
}

/// What a provider can do beyond embedding, for the parts of the app that show its state or set its pace.
/// Optional: a provider that does not adopt it is simply reported as unloaded and runs at its own pace.
public protocol EmbeddingRuntimeControl: AnyObject, Sendable {
    func isLoaded() async -> Bool
    /// How long the last model load took, for the expert card.
    func lastLoadDuration() async -> Double?
    /// Changes how many threads inference may use from the next call on.
    func setThreadBudget(_ threads: Int) async
    /// Keeps the model in memory instead of releasing it after a quiet spell ("memory always ready").
    func setKeepLoaded(_ keep: Bool) async
}
