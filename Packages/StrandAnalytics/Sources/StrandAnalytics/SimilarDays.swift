import Foundation

/// "Days like these" (plan 2026-12-12, package 4): the wearer's own past days, nights or sessions that looked most like
/// one in question, and what came after them. A neighbour search over short rows of figures, each figure measured
/// against its own spread in the wearer's history so no unit outweighs another. It counts; it never says why. Pure and
/// database-free: callers hand in the rows they read.
public enum SimilarDays {

    /// One figure of a row. `circular` figures wrap (a bedtime at 23:50 is close to one at 00:10): give the period.
    public struct Dimension: Sendable, Equatable {
        public let name: String
        public let weight: Double
        public let period: Double?

        public init(_ name: String, weight: Double = 1, period: Double? = nil) {
            self.name = name
            self.weight = weight
            self.period = period
        }
    }

    /// A day, night or session as figures in the order of the dimensions; nil where it has none.
    public struct Row: Sendable, Equatable {
        public let key: String
        public let values: [Double?]

        public init(key: String, values: [Double?]) {
            self.key = key
            self.values = values
        }
    }

    public struct Neighbor: Sendable, Equatable {
        public let key: String
        /// Root mean square of the figure differences, each in units of its own spread. Below 1: closer than a
        /// typical day differs from another.
        public let distance: Double
        /// How many figures both rows had.
        public let shared: Int

        public init(key: String, distance: Double, shared: Int) {
            self.key = key
            self.distance = distance
            self.shared = shared
        }
    }

    /// The gate for showing neighbours at all (owner, 2026-12-12): sixty days of history and eight good neighbours.
    public static let minimumHistory = 60
    public static let minimumNeighbors = 8
    /// A neighbour counts as good when it is on average within this many spreads of the day in question.
    public static let goodDistance = 1.0

    /// The spread of each figure over the history: the median absolute deviation scaled to a standard deviation
    /// (×1.4826), which a few odd days cannot inflate; nil where fewer than five rows have the figure or all agree.
    public static func spreads(_ rows: [Row], dimensions: [Dimension]) -> [Double?] {
        dimensions.indices.map { i in
            let values = rows.compactMap { $0.values.indices.contains(i) ? $0.values[i] : nil }
            guard values.count >= 5 else { return nil }
            let mad: Double
            if let period = dimensions[i].period {
                // Around the circular mean, so a bedtime spread over midnight is not read as twelve hours wide.
                let centre = circularMean(values, period: period)
                mad = median(values.map { abs(wrapped($0 - centre, period: period)) })
            } else {
                let centre = median(values)
                mad = median(values.map { abs($0 - centre) })
            }
            let spread = mad * 1.4826
            return spread > 0 ? spread : nil
        }
    }

    /// The distance between two rows over the figures both have and whose spread is known; nil when fewer than
    /// `minimumShared` such figures exist.
    public static func distance(_ a: Row, _ b: Row, dimensions: [Dimension], spreads: [Double?],
                                minimumShared: Int = 3) -> (value: Double, shared: Int)? {
        var sum = 0.0
        var weights = 0.0
        var shared = 0
        for i in dimensions.indices {
            guard i < a.values.count, i < b.values.count, i < spreads.count,
                  let x = a.values[i], let y = b.values[i], let spread = spreads[i] else { continue }
            var diff = x - y
            if let period = dimensions[i].period { diff = wrapped(diff, period: period) }
            let z = diff / spread
            sum += dimensions[i].weight * z * z
            weights += dimensions[i].weight
            shared += 1
        }
        guard shared >= minimumShared, weights > 0 else { return nil }
        return ((sum / weights).squareRoot(), shared)
    }

    /// The `limit` rows of `history` closest to `target`, closest first, never the target itself. `exclude` drops
    /// rows (the days right around the target, which share its week and say little).
    public static func neighbors(of target: Row, in history: [Row], dimensions: [Dimension], spreads: [Double?],
                                 limit: Int = 12, minimumShared: Int = 3,
                                 exclude: (Row) -> Bool = { _ in false }) -> [Neighbor] {
        history.compactMap { row -> Neighbor? in
            guard row.key != target.key, !exclude(row),
                  let d = distance(target, row, dimensions: dimensions, spreads: spreads,
                                   minimumShared: minimumShared) else { return nil }
            return Neighbor(key: row.key, distance: d.value, shared: d.shared)
        }
        .sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.key < $1.key }
        .prefix(limit)
        .map { $0 }
    }

    /// The good neighbours, or none when the history is too short or fewer than `minimumNeighbors` are good: a
    /// readout that shows anything rests on enough days to count.
    public static func goodNeighbors(of target: Row, in history: [Row], dimensions: [Dimension],
                                     limit: Int = 12, exclude: (Row) -> Bool = { _ in false }) -> [Neighbor] {
        guard history.count >= minimumHistory else { return [] }
        let spreads = spreads(history, dimensions: dimensions)
        let found = neighbors(of: target, in: history, dimensions: dimensions, spreads: spreads, limit: limit,
                              exclude: exclude)
            .filter { $0.distance <= goodDistance }
        return found.count >= minimumNeighbors ? found : []
    }

    /// What came after the neighbours: of those with an outcome, how many had each one. Sorted by count, then by
    /// name, so the same rows always read the same.
    public struct Outcome: Sendable, Equatable {
        public let label: String
        public let count: Int

        public init(label: String, count: Int) {
            self.label = label
            self.count = count
        }
    }

    public static func outcomes(of neighbors: [Neighbor], _ outcome: (String) -> [String]) -> (counted: Int, outcomes: [Outcome]) {
        var tally: [String: Int] = [:]
        var counted = 0
        for n in neighbors {
            let labels = Set(outcome(n.key))
            guard !labels.isEmpty else { continue }
            counted += 1
            for label in labels { tally[label, default: 0] += 1 }
        }
        let sorted = tally.map { Outcome(label: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.label < $1.label }
        return (counted, sorted)
    }

    /// The mean of a figure over the neighbours that have it (what the next morning's Charge was, say), nil without
    /// any.
    public static func mean(of neighbors: [Neighbor], _ value: (String) -> Double?) -> (mean: Double, count: Int)? {
        let values = neighbors.compactMap { value($0.key) }
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count), values.count)
    }

    // MARK: Helpers

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// A difference brought into −period/2 ... period/2.
    static func wrapped(_ diff: Double, period: Double) -> Double {
        var d = diff.truncatingRemainder(dividingBy: period)
        if d > period / 2 { d -= period }
        if d < -period / 2 { d += period }
        return d
    }

    static func circularMean(_ values: [Double], period: Double) -> Double {
        let angles = values.map { $0 / period * 2 * .pi }
        let s = angles.map(sin).reduce(0, +)
        let c = angles.map(cos).reduce(0, +)
        var mean = atan2(s, c) / (2 * .pi) * period
        if mean < 0 { mean += period }
        return mean
    }
}
