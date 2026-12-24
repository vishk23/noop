import Foundation

/// The coach's question routing by meaning, in every app language (plan 2026-12-12, package 3).
///
/// `CoachLocalQueryRouter` decides from an English and German word list which tools a question may open, and only
/// the cheap model helped every other language, when there is one. This reads the question's embedding instead (the
/// memory model's vector, which the memory search computes for the same question anyway) and puts it through a
/// small classifier trained on anchor questions in all ten app languages (`Tools/coach_routes/routes.json`,
/// weights in `CoachRouteWeights.swift`).
///
/// Measured on 80 held-out questions, 40 of them ordinary coaching questions: 76 routed right, none opened a tool
/// by mistake, none opened the wrong tool. A miss leaves the question where it was before (lexicon or cheap
/// model), so this can only add a route, never take one away; the tool list still passes the consent filter.
enum CoachRouteClassifier {
    enum Route: String, CaseIterable {
        case history, workouts, catalog, logs, none
    }

    /// Below this probability the question stays unrouted. Chosen on the held-out questions: no ordinary question
    /// reached it, while 36 of the 40 routed ones did.
    static let threshold: Float = 0.4

    /// A history route carries no day count (the tools take their own window); the policy only asks whether there
    /// is one.
    static let nominalHistoryDays = 365

    /// The most likely route other than `none` and its probability, or nil for a vector of the wrong size.
    static func classify(_ vector: [Float]) -> (route: Route, probability: Float)? {
        guard vector.count == dimensions else { return nil }
        let scores = model.map { row in zip(row.weights, vector).reduce(row.bias) { $0 + $1.0 * $1.1 } }
        let top = scores.max() ?? 0
        let exps = scores.map { Float(exp(Double($0 - top))) }
        let total = exps.reduce(0, +)
        guard total > 0 else { return nil }
        var best: (route: Route, probability: Float)?
        for (index, row) in model.enumerated() where row.route != .none {
            let p = exps[index] / total
            if best == nil || p > best!.probability { best = (row.route, p) }
        }
        return best
    }

    /// The routing this vector asks for, or nil when no route reaches the threshold.
    static func routing(for vector: [Float]) -> CoachQuestionRouting? {
        guard let verdict = classify(vector), verdict.probability >= threshold else { return nil }
        var routing = CoachQuestionRouting.none
        switch verdict.route {
        case .history:
            routing.historyDays = nominalHistoryDays
        case .workouts:
            routing.historyDays = nominalHistoryDays
            routing.wantsWorkoutHistory = true
        case .catalog:
            routing.wantsDataCatalog = true
        case .logs:
            routing.wantsPersonalLogs = true
        case .none:
            return nil
        }
        return routing
    }

    static let dimensions = 256

    private static let model: [(route: Route, weights: [Float], bias: Float)] = trained.map {
        ($0.route, decodeFloats($0.weights), $0.bias)
    }

    /// Little-endian Float32 values from base64, as the generator writes them.
    static func decodeFloats(_ base64: String) -> [Float] {
        guard let data = Data(base64Encoded: base64) else { return [] }
        return stride(from: 0, to: data.count - 3, by: 4).map { offset in
            let bits = UInt32(data[data.startIndex + offset])
                | UInt32(data[data.startIndex + offset + 1]) << 8
                | UInt32(data[data.startIndex + offset + 2]) << 16
                | UInt32(data[data.startIndex + offset + 3]) << 24
            return Float(bitPattern: bits)
        }
    }
}
