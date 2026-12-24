import Foundation

// MeasuredVO2.swift — the one VO₂max every surface heads with (Training plan phase 3, §9.3 Paket 0, Q31 and Q76).
//
// One fact, one source. Only a measurement heads a screen:
//   1. a value the wearer entered (a lab test, another device's test), for a year from the day it was measured;
//   2. otherwise a test with the strap of the last three months (`FitnessFieldTests`, Q78);
//   3. otherwise Apple Watch's Cardio Fitness readings from Apple Health;
//   4. otherwise Health Connect's VO₂max readings (Android: another device's measurement).
// NOOP's own weekly estimate (`vo2max_est`, Nes 2011 / Uth 2004) and the walk and run estimate stay computed, but
// only for the Lab: they predict fitness from resting heart rate and activity, which other readouts already use.
// `HealthspanVO2` (AgeLess) resolves its six-month median from the same two first sources and the same manual
// validity, so the headline and the age can never follow different measurements.

public enum MeasuredVO2 {

    public enum Source: String, Equatable, Sendable, Codable {
        /// A value the wearer entered.
        case lab
        /// A test with the strap (`FitnessFieldTests`, Q78): the mile walk, the 12-minute run or a race.
        case strapTest
        /// Apple Watch's Cardio Fitness, read from Apple Health.
        case appleHealth
        /// A VO₂max another device wrote to Health Connect.
        case healthConnect
    }

    /// What the reader should know about the number beside it.
    public enum Note: String, Equatable, Sendable, Codable {
        /// Watch estimates tend to read lower than a lab test for many people. Not attached to any reading while
        /// `watchNoteVerified` is false.
        case watchTendsToReadLow
    }

    /// Whether the direction of the watch's deviation from a lab test has been checked against a source
    /// (docs/fork/TRAINING_LOAD_PLAN.md §9.6 lists it as unconfirmed). Until then no screen and no coach context
    /// says that a watch reads low, since that would be a claim the app cannot back.
    public static let watchNoteVerified = false

    /// The catalogue key of the measured VO₂max every headline and tile reads, and the key of NOOP's own
    /// estimate, which only the Lab shows.
    public static let measuredKey = "vo2max"
    public static let estimateKey = "vo2max_est"

    /// The key a saved tile, card or route should read now: the estimate's key becomes the measured one, every
    /// other key is kept. Saved Today tiles from before the estimate left the headlines are read through this,
    /// so nobody loses a tile and nobody keeps an estimate on Today.
    public static func headlineKey(_ key: String) -> String { key == estimateKey ? measuredKey : key }

    public struct Reading: Equatable, Sendable {
        public let value: Double
        public let source: Source
        /// The day the value was measured ("yyyy-MM-dd").
        public let day: String
        public let note: Note?

        public init(value: Double, source: Source, day: String, note: Note?) {
            self.value = value
            self.source = source
            self.day = day
            self.note = note
        }

        /// The segment a `VO2maxReading` of this value carries, so a line is only drawn within one source.
        public var segment: String { MeasuredVO2.segment(for: source) }

        /// The note in plain English, for the coach's context; screens word `note` themselves.
        public var plainNote: String? {
            switch note {
            case .watchTendsToReadLow?: return "Watch readings tend to be lower than a lab test for many people."
            case nil: return nil
            }
        }
    }

    /// The segment ids: the stored source ids for the two health stores, "manual" for an entered value.
    public static let manualSegment = "manual"
    public static let strapTestSegment = "strap-test"
    public static let appleHealthSegment = "apple-health"
    public static let healthConnectSegment = "health-connect"

    public static func segment(for source: Source) -> String {
        switch source {
        case .lab: return manualSegment
        case .strapTest: return strapTestSegment
        case .appleHealth: return appleHealthSegment
        case .healthConnect: return healthConnectSegment
        }
    }

    /// The measured VO₂max on `day`: the entered value while it counts, else a strap test of the last three
    /// months (Q78), else the latest Apple Health reading, else the latest Health Connect reading. Nil without
    /// any measurement; never an estimate from resting heart rate.
    public static func resolve(manual: (day: String, value: Double)?,
                               appleHealth: [(day: String, value: Double)],
                               healthConnect: [(day: String, value: Double)] = [],
                               strapTests: [FitnessFieldTests.Result] = [],
                               through day: String) -> Reading? {
        if let entry = HealthspanVO2.validManual(manual, on: day) {
            return Reading(value: entry.value, source: .lab, day: entry.day, note: nil)
        }
        if let test = FitnessFieldTests.current(strapTests, on: day) {
            return Reading(value: test.vo2max, source: .strapTest, day: test.day, note: nil)
        }
        if let latest = latest(appleHealth, through: day) {
            return Reading(value: latest.value, source: .appleHealth, day: latest.day,
                           note: watchNoteVerified ? .watchTendsToReadLow : nil)
        }
        if let latest = latest(healthConnect, through: day) {
            return Reading(value: latest.value, source: .healthConnect, day: latest.day, note: nil)
        }
        return nil
    }

    /// The readings of the headline's source up to `day`, oldest first, for a line: the one entered value, or
    /// every reading of the health store the headline came from.
    public static func line(for reading: Reading?, appleHealth: [(day: String, value: Double)],
                            strapTests: [FitnessFieldTests.Result] = [],
                            healthConnect: [(day: String, value: Double)] = [],
                            through day: String) -> [VO2maxReading] {
        guard let reading else { return [] }
        let points: [(day: String, value: Double)]
        switch reading.source {
        case .lab: points = [(reading.day, reading.value)]
        case .strapTest: points = strapTests.map { (day: $0.day, value: $0.vo2max) }
        case .appleHealth: points = appleHealth
        case .healthConnect: points = healthConnect
        }
        return points.filter { $0.value > 0 && $0.day <= day }
            .sorted { $0.day < $1.day }
            .map { VO2maxReading(day: $0.day, value: $0.value, segment: reading.segment) }
    }

    private static func latest(_ points: [(day: String, value: Double)], through day: String)
        -> (day: String, value: Double)? {
        points.filter { $0.value > 0 && $0.day <= day }.max { $0.day < $1.day }
    }
}
