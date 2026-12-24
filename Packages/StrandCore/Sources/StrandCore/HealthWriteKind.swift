import Foundation

/// The kinds of data NOOP writes to the phone's health store, each with its own switch. Apple Health and Health
/// Connect share the list, so a kind cannot be written on one platform without a switch on the other. Meals are
/// not here: the Food page has had its own switch since the food log.
public enum HealthWriteKind: String, CaseIterable, Sendable {
    case sleep, heartRate, vitals, workouts, weight, steps

    /// What an untouched switch means. Steps start off: the strap only estimates them from wrist movement, only a
    /// 5.0/MG counts them at all, and a phone or watch usually writes the better figure (#528, #249).
    public var isOnByDefault: Bool { self != .steps }

    public var storageKey: String { "health.write.\(rawValue)" }

    public func isOn(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: storageKey) as? Bool ?? isOnByDefault
    }
}
