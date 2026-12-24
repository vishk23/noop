import Foundation

// MARK: - Training Studio: published strength programmes (round-2 plan D, "strength features the Studio would lose")
//
// The old planner ran StrongLifts 5×5 and Greyskull LP as published (`TrainingProgramCatalog`). The Studio runs the same
// routines: the strength days take the programme's sessions in turn, A, B, A one week and B, A, B the next
// (`StudioGrowth.alternates`), with the programme's own progression. Nothing is invented: the sessions are read from
// the catalogue's builder, so both planners prescribe the same sets.
//
// Analysis migration required: no. The plan is input.

public enum StudioProgrammes {
    public struct Programme: Equatable, Sendable {
        public let id: String
        public let name: String
        public let attribution: String
        public let policy: ProgressionPolicy
        /// The sessions in their turn order.
        public let sessions: [(title: String, exercises: [StudioExercise])]

        public static func == (a: Programme, b: Programme) -> Bool { a.id == b.id }
    }

    /// The programme ids the Studio offers.
    public static let ids = ["stronglifts-5x5", "greyskull-lp"]

    public static func programme(_ id: String) -> Programme? {
        guard ids.contains(id),
              let template = TrainingProgramCatalog.templates(exercises: []).first(where: { $0.id == id }) else { return nil }
        let built = template.make(0, 2.5)
        let order = built.program.origin.rotation ?? built.routines.map(\.id)
        let routines = order.compactMap { rid in built.routines.first { $0.id == rid } }
        let policy = routines.first?.defaultProgression.policy ?? .linear
        let sessions = routines.map { r -> (String, [StudioExercise]) in
            (r.title, r.exercises.enumerated().map { i, ex in
                StudioExercise(id: "e\(i)", exerciseId: ex.exerciseId, sets: ex.sets.map { set in
                    StudioSet(kind: set.phase == .warmup ? .warmup : (set.repsMax == nil ? .amrap : .working),
                              repsMin: set.repsMin, repsMax: set.repsMax)
                }, restSeconds: ex.restSeconds, why: [.programme(id)])
            })
        }
        return Programme(id: id, name: built.program.origin.name ?? template.title,
                         attribution: built.program.origin.attribution ?? "", policy: policy,
                         sessions: sessions.map { (title: $0.0, exercises: $0.1) })
    }
}
