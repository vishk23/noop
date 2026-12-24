import XCTest
import StrandAnalytics
@testable import StrandCore
import WhoopStore

/// Every catalogue entry's settings for "What went together", checked entry by entry: the step an amount is compared
/// in, how that step is written, which way each outcome counts as better, and that every key the comparison names
/// exists. The comparison itself is the same for every entry and is checked in `JournalEffectFormulaTests`.
final class JournalCatalogueEffectTests: XCTestCase {

    private var amountEntries: [JournalBehaviourDef] {
        JournalBehaviourCatalog.all.filter { $0.captures.contains(.amount) || $0.captures.contains(.duration) }
    }

    /// An amount is compared in a step a person would take (a usual dose, ten minutes, one drink), never per
    /// milligram or per minute, which wrote "Mood 0.02 higher for each unit more".
    func testEveryAmountIsComparedInAStepThatMeansSomething() {
        XCTAssertFalse(amountEntries.isEmpty)
        for def in amountEntries {
            let step = JournalInsights.amountStep(def.id)
            switch def.unit {
            case .drinks: XCTAssertEqual(step, 1, def.id)
            case .minutes: XCTAssertEqual(step, 10, def.id)
            case .some where def.id == "caffeine": XCTAssertEqual(step, 100)
            case .some:
                if let usual = def.presets.map(\.amount).min() {
                    XCTAssertEqual(step, usual, "\(def.id): the smallest usual dose")
                } else {
                    XCTAssertGreaterThan(step, 1, "\(def.id): never one \(def.unit!.rawValue)")
                }
            case .none: XCTFail("\(def.id) captures an amount without a unit")
            }
        }
        XCTAssertEqual(JournalInsights.amountStep("magnesium"), 200)
        XCTAssertEqual(JournalInsights.amountStep("protein"), 10)
        // An own entry takes the step of its unit.
        XCTAssertEqual(JournalInsights.amountStep("own-1", unit: "minutes"), 10)
        XCTAssertEqual(JournalInsights.amountStep("own-2", unit: "ml"), 250)
        XCTAssertEqual(JournalInsights.amountStep("own-3", unit: nil), 1)
    }

    /// The card names the step with its unit, in the app's language and grammatical number.
    func testTheStepIsWrittenWithItsUnit() {
        XCTAssertEqual(JournalInsights.stepText("caffeine", unit: nil, languageTag: "en"), "100 mg")
        XCTAssertEqual(JournalInsights.stepText("magnesium", unit: nil, languageTag: "en"), "200 mg")
        XCTAssertEqual(JournalInsights.stepText("melatonin", unit: nil, languageTag: "en"), "0.5 mg")
        XCTAssertEqual(JournalInsights.stepText("sauna", unit: nil, languageTag: "en"), "10 min")
        XCTAssertEqual(JournalInsights.stepText("alcohol", unit: nil, languageTag: "en"), "1 drink")
        XCTAssertEqual(JournalInsights.stepText("alcohol", unit: nil, languageTag: "de"), "1 Getränk")
        XCTAssertEqual(JournalInsights.stepText("melatonin", unit: nil, languageTag: "de"), "0,5 mg")
        XCTAssertEqual(JournalInsights.stepText("own-1", unit: "minutes", languageTag: "en"), "10 min")
        for def in amountEntries {
            XCTAssertNotEqual(JournalInsights.stepText(def.id, unit: nil, languageTag: "en"), "1", def.id)
        }
    }

    /// The daily pass divides every logged amount by that same step, and a time logged as a start and an end (how
    /// the journal stores a duration) counts as its minutes.
    func testThePassComparesAmountsInTheSameStep() {
        let day = "2026-11-02"
        func observation(_ id: String, _ amount: Double?, _ unit: String?, minutes: Double? = nil) -> JournalObservation {
            JournalObservation(day: day, behaviourId: id, answer: true, amount: amount, unit: unit, count: 1,
                               durationMinutes: minutes, provenance: .wearer)
        }
        let input = JournalEffectsPass.makeInput(
            observations: [observation("sauna", nil, nil, minutes: 20), observation("magnesium", 400, "mg"),
                           observation("alcohol", 2, "drinks"), observation("meditation", 15, "minutes")],
            dailyRows: [], onsets: [:], outcomes: [:])
        XCTAssertEqual(input.amounts["sauna"]?[day], 2)
        XCTAssertEqual(input.amounts["meditation"]?[day], 1.5)
        XCTAssertEqual(input.amounts["magnesium"]?[day], 2)
        XCTAssertEqual(input.amounts["alcohol"]?[day], 2)
    }

    /// Lower is better for resting heart rate, tension, soreness and tiredness, higher for everything else; every
    /// outcome the comparison runs has a place on the cards and a name for the coach.
    func testEveryOutcomeHasADirectionAPlaceAndAName() {
        let outcomes = JournalEffectEngine.bodyOutcomes + JournalEffectEngine.feelingOutcomes
        XCTAssertEqual(Set(outcomes), Set(JournalInsights.outcomeOrder))
        XCTAssertEqual(Set(outcomes.filter { !JournalInsights.higherIsBetter($0) }),
                       ["rhr", "tension", "muscle_soreness", "tiredness"])
        for outcome in outcomes { XCTAssertNotNil(JournalInsights.coachOutcome[outcome], outcome) }
    }

    /// The feelings the comparison treats as outcomes are the catalogue's scales, and every key it names exists.
    func testEveryKeyTheComparisonNamesIsInTheCatalogue() {
        XCTAssertEqual(Set(JournalBehaviourCatalog.outcomeScales), Set(JournalEffectEngine.feelingOutcomes))
        for id in JournalBehaviourCatalog.outcomeScales + Array(JournalEffectEngine.nightScales) {
            XCTAssertEqual(JournalBehaviourCatalog.behaviour(id)?.kind, .scale, id)
        }
        let input = JournalEffectsPass.makeInput(observations: [], dailyRows: [], onsets: [:], outcomes: [:])
        XCTAssertFalse(input.exclusionKeys.isEmpty)
        for id in input.exclusionKeys { XCTAssertNotNil(JournalBehaviourCatalog.behaviour(id), id) }
        for id in ["caffeine_late", "alcohol_late", "late_meal"] {
            XCTAssertEqual(JournalBehaviourCatalog.behaviour(id)?.kind, .derived, id)
        }
    }
}
