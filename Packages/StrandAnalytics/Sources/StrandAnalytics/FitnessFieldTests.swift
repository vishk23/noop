import Foundation

// FitnessFieldTests.swift — VO₂max from a test with the strap (Training Load plan §9.8, Q78): the second rank of
// the one VO₂max (`MeasuredVO2`), after a lab value and before a watch. Checked against the sources on 2026-11-30:
//   - the one-mile walk test (Kline et al. 1987, Med Sci Sports Exerc 19:253; the Rockport walk test), in its
//     relative form: VO₂max = 132.853 − 0.0769·weight(lb) − 0.3877·age + 6.315·sex(male 1) − 3.2649·time(min)
//     − 0.1565·heart rate at the end. Developed on adults of 30 to 69; known to read high at low fitness;
//   - the 12-minute run (Cooper 1968, JAMA 203:201): VO₂max = 0.02235·metres − 11.29; known to read low at low and
//     high at high fitness;
//   - a race over Daniels and Gilbert's formula (`RunAnchor.vdot`).
// A test counts for about three months (`validDays`); then the app offers it again.

public enum FitnessFieldTests {

    public enum Kind: String, Codable, CaseIterable, Sendable {
        case walkMile, cooper12, race
        /// The six-minute walk of the self tests (`SelfTests`, Q30): run in the logger like the others, but its result
        /// is metres, stored with the self tests, never a VO₂max.
        case sixMinuteWalk

        /// The sport a test is recorded as, the same on both platforms.
        public var sport: String { self == .walkMile || self == .sixMinuteWalk ? "Walking" : "Running" }
    }

    public struct Result: Codable, Equatable, Sendable {
        public let kind: Kind
        public let day: String
        public let vo2max: Double

        public init(kind: Kind, day: String, vo2max: Double) {
            self.kind = kind; self.day = day; self.vo2max = vo2max
        }
    }

    /// How long a test result heads the VO₂max, and when the test is offered again.
    public static let validDays = 92
    /// The test is offered six to eight weeks after the last one.
    public static let offerAfterDays = 42

    public static let mileMeters = 1_609.344
    /// The ages Kline's sample covered; outside them the result is shown with the note.
    public static let walkAges = 30...69

    /// The one-mile walk test. `minutes` is the time for the mile, `endHeartRate` the pulse at its end.
    public static func walkMile(weightKg: Double, age: Int, male: Bool, minutes: Double, endHeartRate: Double) -> Double? {
        guard weightKg > 0, age > 0, minutes > 0, endHeartRate > 40 else { return nil }
        let pounds = weightKg / 0.45359237
        let v = 132.853 - 0.0769 * pounds - 0.3877 * Double(age) + 6.315 * (male ? 1 : 0)
            - 3.2649 * minutes - 0.1565 * endHeartRate
        return v > 0 ? v : nil
    }

    /// The 12-minute run from the metres covered.
    public static func cooper12(meters: Double) -> Double? {
        let v = 0.02235 * meters - 11.29
        return meters > 0 && v > 0 ? v : nil
    }

    /// The setting both platforms keep the test results under, as a JSON list.
    public static let settingsKey = "fitness.fieldTests"

    public static func decode(_ raw: String?) -> [Result] {
        guard let raw, let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([Result].self, from: data) else { return [] }
        return list
    }

    public static func encode(_ results: [Result]) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return (try? e.encode(results)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// The stored results (the iPhone's settings; on Android the host passes them).
    public static func stored(_ defaults: UserDefaults = .standard) -> [Result] {
        decode(defaults.string(forKey: settingsKey))
    }

    /// Stores a new result; one per day and kind, the newest kept.
    /// Stores a finished test where it belongs: the six-minute walk's metres with the self tests, every other
    /// result as a VO₂max. One rule for both apps.
    public static func recordFinished(kind: Kind, value: Double, day: String, defaults: UserDefaults = .standard) {
        if kind == .sixMinuteWalk {
            SelfTests.record(.init(kind: .sixMinuteWalk, day: day, value: value), defaults: defaults)
        } else {
            record(.init(kind: kind, day: day, vo2max: value), defaults: defaults)
        }
    }

    public static func record(_ result: Result, defaults: UserDefaults = .standard) {
        let kept = stored(defaults).filter { !($0.day == result.day && $0.kind == result.kind) } + [result]
        defaults.set(encode(kept.sorted { $0.day < $1.day }), forKey: settingsKey)
    }

    /// Where a test running inside a workout stands.
    public enum Progress: Equatable, Sendable {
        /// Still going: metres or seconds left.
        case metersLeft(Double)
        case secondsLeft(Double)
        /// Done, with the VO₂max.
        case done(Double)
        /// Ended without what it needs (no pulse at the end of the walk, no route).
        case failed
    }

    /// The one rule both apps run every second of a test workout: the walk ends at a mile with the elapsed time
    /// and the pulse at that moment, the run at twelve minutes with the distance.
    public static func progress(kind: Kind, elapsedSeconds: Double, meters: Double, pulse: Double?,
                                weightKg: Double, age: Int, male: Bool) -> Progress {
        switch kind {
        case .walkMile:
            guard meters >= mileMeters else { return .metersLeft(mileMeters - meters) }
            guard let pulse, let v = walkMile(weightKg: weightKg, age: age, male: male, minutes: elapsedSeconds / 60,
                                              endHeartRate: pulse) else { return .failed }
            return .done(v)
        case .sixMinuteWalk:
            return SelfTests.walkProgress(elapsedSeconds: elapsedSeconds, meters: meters)
        case .cooper12, .race:
            guard elapsedSeconds >= 12 * 60 else { return .secondsLeft(12 * 60 - elapsedSeconds) }
            guard let v = cooper12(meters: meters) else { return .failed }
            return .done(v)
        }
    }

    /// The newest test still valid on `day`, nil without one.
    public static func current(_ results: [Result], on day: String) -> Result? {
        results.filter { $0.day <= day && StrengthSession.daysBetween($0.day, and: day) <= validDays }
            .max { $0.day < $1.day }
    }

    /// Whether to offer the test on `day`: never taken, or the last one six weeks back or more.
    public static func shouldOffer(_ results: [Result], on day: String) -> Bool {
        guard let last = results.filter({ $0.day <= day }).max(by: { $0.day < $1.day }) else { return true }
        return StrengthSession.daysBetween(last.day, and: day) >= offerAfterDays
    }
}
