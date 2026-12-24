import Foundation

/// The voluntary self tests of the fitness profile (Training Load plan §9.3 Paket 4, Q30, Q74): a six-minute walk,
/// a thirty-second chair stand and push-ups, every six to eight weeks, compared only with the wearer's own last
/// result, never with a norm. From sixty the push-ups are done against a table edge (the variant Q74 asks for).
///
/// A change smaller than the smallest change a test can tell apart reads "about the same": 25 m for the walk (the
/// upper end of the 14 to 30 m usually named as a meaningful change), 2 repetitions for the chair stand and the
/// push-ups. NOOP's own round figures, named as such.
///
/// Analysis migration required: no. The wearer's own entries, stored as a setting (`settingsKey`, in the backup).
public enum SelfTests {
    public enum Kind: String, Codable, CaseIterable, Sendable { case sixMinuteWalk, chairStand, pushUps }
    public enum Direction: String, Codable, Sendable { case better, same, lower, first }

    public struct Result: Codable, Equatable, Sendable {
        public let kind: Kind
        public let day: String
        /// Metres for the walk, repetitions for the others.
        public let value: Double
        public init(kind: Kind, day: String, value: Double) { self.kind = kind; self.day = day; self.value = value }
    }

    public static let settingsKey = "fitness.selfTests"
    public static let walkSeconds = 360.0
    public static let offerAfterDays = 42
    public static let tableVariantAge = 60

    public static func smallestChange(_ k: Kind) -> Double { k == .sixMinuteWalk ? 25 : 2 }

    public static func decode(_ raw: String?) -> [Result] {
        guard let raw, let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([Result].self, from: data) else { return [] }
        return list
    }

    public static func encode(_ results: [Result]) -> String {
        (try? JSONEncoder().encode(results)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    public static func stored(_ defaults: UserDefaults = .standard) -> [Result] { decode(defaults.string(forKey: settingsKey)) }

    /// Adds a result; a second one of the same test on the same day replaces the first.
    public static func record(_ result: Result, defaults: UserDefaults = .standard) {
        var list = stored(defaults).filter { !($0.kind == result.kind && $0.day == result.day) }
        list.append(result)
        defaults.set(encode(list), forKey: settingsKey)
    }

    /// The newest result of a test and how it compares with the one before.
    public static func latest(_ kind: Kind, in results: [Result]) -> (result: Result, direction: Direction, change: Double?)? {
        let own = results.filter { $0.kind == kind }.sorted { $0.day < $1.day }
        guard let last = own.last else { return nil }
        guard own.count >= 2 else { return (last, .first, nil) }
        let delta = last.value - own[own.count - 2].value
        let dir: Direction = abs(delta) < smallestChange(kind) ? .same : (delta > 0 ? .better : .lower)
        return (last, dir, delta)
    }

    /// Whether to offer a test: never done, or last done six weeks ago or more.
    public static func shouldOffer(_ kind: Kind, in results: [Result], on day: String) -> Bool {
        guard let last = results.filter({ $0.kind == kind && $0.day <= day }).max(by: { $0.day < $1.day }) else { return true }
        return StrengthSession.daysBetween(last.day, and: day) >= offerAfterDays
    }

    /// The walk's rule each second inside a workout: seconds left, then the measured metres at six minutes.
    public static func walkProgress(elapsedSeconds: Double, meters: Double) -> FitnessFieldTests.Progress {
        guard elapsedSeconds >= walkSeconds else { return .secondsLeft(walkSeconds - elapsedSeconds) }
        return meters > 50 ? .done(meters) : .failed
    }
}
