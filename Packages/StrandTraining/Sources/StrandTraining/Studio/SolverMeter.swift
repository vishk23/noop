import Foundation

// MARK: - Training Studio: how much work the solver did
//
// Counts the solver's work per strategy (round-2 plan A.6) so the persona bank can pin it: the counts are
// deterministic, so a change that makes the search explode shows as a changed number in review, long before a slow
// phone does. Nothing in the app reads it; `PlanSolver.measure` turns it on for one solve through a task-local box, so
// the public solving API stays as it is.
//
// The theoretical ceiling per strategy is (greedySteps × menu + localRounds × (n + n × menu)) placements of at most
// `SolverWeights.placementNodes` nodes each; the memo makes most of them free.
//
// Analysis migration required: no.

struct SolverMeter: Codable, Equatable, Sendable {
    /// Placements searched (memo misses) and answered from the memo.
    var placements = 0
    var memoHits = 0
    /// Search nodes over all placements, and placements whose search stopped at the node limit.
    var nodes = 0
    var cappedPlacements = 0
    /// Objective evaluations of the week search.
    var objectiveEvaluations = 0
    /// Season passes: one per growth or race-week check of a phase template.
    var seasonPasses = 0
    /// Audit runs.
    var auditRuns = 0

    /// One line for the golden file.
    var line: String {
        "placements \(placements) memo \(memoHits) nodes \(nodes) capped \(cappedPlacements) "
            + "objectives \(objectiveEvaluations) season \(seasonPasses) audits \(auditRuns)"
    }

    /// The box a measured solve writes into; nil outside `PlanSolver.measure`, where counting costs nothing.
    @TaskLocal static var box: Box?

    final class Box: @unchecked Sendable {
        var current = SolverMeter()
        var byStrategy: [StudioStrategy.Kind: SolverMeter] = [:]
        private var strategy: StudioStrategy.Kind?

        func begin(_ kind: StudioStrategy.Kind) {
            finish()
            strategy = kind
            current = SolverMeter()
        }

        func finish() {
            if let strategy { byStrategy[strategy] = current }
            strategy = nil
        }
    }

    static func count(_ change: (inout SolverMeter) -> Void) {
        guard let box else { return }
        change(&box.current)
    }
}

extension PlanSolver {
    /// Solves `request` and returns the work each strategy took (`SolverMeter`), for the persona bank.
    static func measure(_ request: StudioRequest, catalog: [TrainingExercise]) -> [StudioStrategy.Kind: SolverMeter] {
        let box = SolverMeter.Box()
        SolverMeter.$box.withValue(box) { _ = solve(request, catalog: catalog) }
        box.finish()
        return box.byStrategy
    }
}
