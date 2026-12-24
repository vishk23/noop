import XCTest
@testable import StrandTraining

/// One exercise under two catalogue ids is one exercise (`ExerciseIdentity`): the planner, the swap sheet and the
/// history all read through the same key.
final class ExerciseIdentityTests: XCTestCase {

    private var library: [TrainingExercise] { TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises }

    func testTheShippedCataloguesHoldEachTitleOnceAfterJoining() {
        let titles = ExerciseIdentity.distinct(library).map { ExerciseIdentity.folded($0.title) }
        let repeated = Dictionary(grouping: titles, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        XCTAssertEqual(repeated, [], "two entries share a title but no identity; give them one")
    }

    func testNoopsOwnEntryWinsOverTheExerciseDatabase() {
        let bench = ExerciseIdentity.distinct(library).filter {
            ExerciseIdentity.folded($0.title) == "barbellbenchpress"
        }
        XCTAssertEqual(bench.map(\.id), ["noop:barbell-bench-press"])
        XCTAssertEqual(ExerciseIdentity.siblings(of: "exdb:0025", in: library),
                       ["exdb:0025", "noop:barbell-bench-press"])
    }

    func testOnlyAReviewedIdentityJoinsHistory() {
        let bench = library.first { $0.id == "exdb:0025" }!
        XCTAssertNotNil(ExerciseIdentity.historyKey(bench))
        let spider = library.filter { ExerciseIdentity.folded($0.title) == "ezbarbellspidercurl" }
        XCTAssertEqual(spider.count, 2)
        XCTAssertTrue(spider.allSatisfy { ExerciseIdentity.historyKey($0) == nil })
    }

    /// Bench press came twice into every chest-focused session, the curl twice into arm-focused ones (2026-12-08).
    func testNoSessionHoldsOneExerciseTwice() {
        for days in 2...6 {
            for focus in [TrainingBodyRegion.chest, .arms, .back, .legs, .shoulders] {
                var request = PlanRequest(daysPerWeek: days)
                request.focus = [focus]
                let draft = PlanBuilder.draft(request, exercises: library, now: 1_000)
                for routine in draft.routines {
                    let keys = routine.exercises.compactMap { entry in
                        library.first { $0.id == entry.exerciseId }.map(ExerciseIdentity.key)
                    }
                    XCTAssertEqual(keys.count, Set(keys).count, "\(days) days, \(focus): \(routine.title)")
                }
            }
        }
    }

    func testTheSwapSheetNeverOffersTheSameExerciseAgain() {
        let bench = library.first { $0.id == "noop:barbell-bench-press" }!
        let offered = ExerciseSwap.suggestions(for: bench, library: library, limit: 50)
        XCTAssertFalse(offered.contains { $0.id == "exdb:0025" })
        XCTAssertEqual(offered.count, Set(offered.map(ExerciseIdentity.key)).count)
    }
}
