import XCTest
@testable import StrandUtterance

final class UtteranceParserTests: XCTestCase {
    /// A wearer with the phone's usual drinks, the starter journal questions and the four statuses.
    private let ctx = UtteranceContext(
        drinks: [
            .init(id: "espresso", names: ["Espresso"], mg: 63),
            .init(id: "coffee", names: ["Coffee"], mg: 95),
            .init(id: "tea", names: ["Schwarztee"], mg: 47),
            .init(id: "cola", names: ["Cola"], mg: 34),
        ],
        journalQuestions: [
            .init(id: "alcohol", names: ["Did you drink any alcohol?"]),
            .init(id: "magnesium", names: ["Did you take magnesium?"]),
            .init(id: "stress", names: ["Did you feel stressed?"]),
            .init(id: "sauna", names: ["Did you use a sauna?"]),
            .init(id: "meditate", names: ["Did you meditate?"]),
        ],
        statuses: [
            .init(id: "active", names: ["Active"]),
            .init(id: "sick", names: ["Sick"]),
            .init(id: "injured", names: ["Injured"]),
            .init(id: "onBreak", names: ["On break"]),
        ])

    private var workout: UtteranceContext { var c = ctx; c.inWorkout = true; return c }

    private func de(_ s: String, _ c: UtteranceContext? = nil) -> UtteranceParse {
        UtteranceParser.parse(s, locale: "de-DE", context: c ?? ctx)
    }

    private func en(_ s: String, _ c: UtteranceContext? = nil) -> UtteranceParse {
        UtteranceParser.parse(s, locale: "en-US", context: c ?? ctx)
    }

    private func assertFull(_ p: UtteranceParse, _ intents: [UtteranceIntent],
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.intents, intents, file: file, line: line)
        XCTAssertEqual(p.confidence, 1.0, file: file, line: line)
        XCTAssertTrue(p.isUsable, file: file, line: line)
    }

    private func weightKg(_ p: UtteranceParse) -> Double? {
        guard p.intents.count == 1, case .weight(let kg) = p.intents[0] else { return nil }
        return kg
    }

    // MARK: Nothing

    func testEmptySentenceGivesNothing() {
        XCTAssertFalse(UtteranceParser.parse("   ", locale: "de-DE").isUsable)
        XCTAssertEqual(UtteranceParser.parse("", locale: "en-US"), .none)
    }

    func testGibberishGivesNothing() {
        XCTAssertEqual(de("Der Hund bellt im Garten"), .none)
        XCTAssertEqual(en("the quick brown fox"), .none)
    }

    func testDeterministic() {
        let a = de("500 ml Wasser und zwei Espresso")
        for _ in 0..<5 { XCTAssertEqual(de("500 ml Wasser und zwei Espresso"), a) }
    }

    // MARK: Water, German

    func testGermanMillilitresOfWater() {
        assertFull(de("500 ml Wasser"), [.hydration(ml: 500)])
    }

    func testGermanNumberWordsWater() {
        assertFull(de("fünfhundert Milliliter Wasser"), [.hydration(ml: 500)])
        assertFull(de("zweihundertfünfzig ml Wasser"), [.hydration(ml: 250)])
    }

    func testGermanGlassAndBottle() {
        assertFull(de("ein Glas Wasser"), [.hydration(ml: 250)])
        assertFull(de("zwei Gläser Wasser"), [.hydration(ml: 500)])
        assertFull(de("eine Flasche Wasser"), [.hydration(ml: 500)])
        assertFull(de("eine große Flasche Wasser"), [.hydration(ml: 500)])
    }

    func testGermanLitresWithDecimalComma() {
        assertFull(de("1,5 Liter Wasser getrunken"), [.hydration(ml: 1500)])
        assertFull(de("zweieinhalb Liter Wasser"), [.hydration(ml: 2500)])
        assertFull(de("anderthalb Liter Wasser"), [.hydration(ml: 1500)])
        assertFull(de("einen halben Liter Wasser"), [.hydration(ml: 500)])
    }

    func testGermanWaterAloneIsAGlassWithLowerConfidence() {
        let p = de("Wasser")
        XCTAssertEqual(p.intents, [.hydration(ml: 250)])
        XCTAssertLessThan(p.confidence, 1)
        XCTAssertTrue(p.isUsable)
    }

    func testAmountWithoutDrinkIsWaterAtLowerConfidence() {
        let p = de("300 ml")
        XCTAssertEqual(p.intents, [.hydration(ml: 300)])
        XCTAssertEqual(p.confidence, 0.8)
    }

    func testNoWaterGivesNothing() {
        XCTAssertEqual(de("kein Wasser"), .none)
    }

    // MARK: Water, English

    func testEnglishWater() {
        assertFull(en("500 ml of water"), [.hydration(ml: 500)])
        assertFull(en("a glass of water"), [.hydration(ml: 250)])
        assertFull(en("two bottles of water"), [.hydration(ml: 1000)])
        assertFull(en("half a liter of water"), [.hydration(ml: 500)])
        assertFull(en("two and a half liters of water"), [.hydration(ml: 2500)])
        assertFull(en("five hundred milliliters of water"), [.hydration(ml: 500)])
        assertFull(en("1.5 l water"), [.hydration(ml: 1500)])
        assertFull(en("a cup of water"), [.hydration(ml: 250)])
    }

    func testGluedUnit() {
        assertFull(en("I drank 750ml water"), [.hydration(ml: 750)])
    }

    // MARK: Caffeine

    func testGermanEspresso() {
        assertFull(de("ein Espresso"), [.caffeine(drinkId: "espresso", mg: 63, count: 1)])
    }

    func testGermanTwoEspressos() {
        assertFull(de("zwei Espresso"), [.caffeine(drinkId: "espresso", mg: 126, count: 2)])
        assertFull(de("2 Espressi"), [.caffeine(drinkId: "espresso", mg: 126, count: 2)])
    }

    func testEnglishPluralDrinks() {
        assertFull(en("three espressos"), [.caffeine(drinkId: "espresso", mg: 189, count: 3)])
        assertFull(en("two colas"), [.caffeine(drinkId: "cola", mg: 68, count: 2)])
    }

    func testDrinkNameTranslated() {
        // The wearer's drink is "Coffee"; the German word reads as it.
        assertFull(de("eine Tasse Kaffee"), [.caffeine(drinkId: "coffee", mg: 95, count: 1)])
        // And the reverse: "Schwarztee" is "black tea".
        assertFull(en("a black tea"), [.caffeine(drinkId: "tea", mg: 47, count: 1)])
    }

    func testCupsOfCoffeeCount() {
        assertFull(en("two cups of coffee"), [.caffeine(drinkId: "coffee", mg: 190, count: 2)])
        assertFull(de("zwei große Tassen Kaffee"), [.caffeine(drinkId: "coffee", mg: 190, count: 2)])
    }

    func testGenericCoffeeFallback() {
        let c = UtteranceContext(drinks: [.init(id: "latte", names: ["Latte macchiato"], mg: 80)])
        let p = de("ein Kaffee", c)
        XCTAssertEqual(p.intents, [.caffeine(drinkId: "latte", mg: 80, count: 1)])
        XCTAssertLessThan(p.confidence, 1)
        XCTAssertTrue(p.isUsable)
    }

    func testCoffeeWithoutAnyCoffeeDrinkGivesNothing() {
        let c = UtteranceContext(drinks: [.init(id: "cola", names: ["Cola"], mg: 34)])
        XCTAssertEqual(de("ein Kaffee", c), .none)
    }

    func testMilligramsOfCaffeine() {
        assertFull(de("100 mg Koffein"), [.caffeine(drinkId: nil, mg: 100, count: 1)])
        assertFull(en("200 milligrams of caffeine"), [.caffeine(drinkId: nil, mg: 200, count: 1)])
    }

    func testDrinkWithItsOwnMilligrams() {
        assertFull(de("ein Espresso mit 80 mg"), [.caffeine(drinkId: "espresso", mg: 80, count: 1)])
    }

    func testNoCoffeeGivesNothing() {
        XCTAssertEqual(de("kein Kaffee"), .none)
    }

    // MARK: Several entries

    func testWaterAndEspresso() {
        assertFull(de("500 ml Wasser und ein Espresso"),
                   [.hydration(ml: 500), .caffeine(drinkId: "espresso", mg: 63, count: 1)])
        assertFull(en("a glass of water and two espressos"),
                   [.hydration(ml: 250), .caffeine(drinkId: "espresso", mg: 126, count: 2)])
    }

    func testCommaSeparatedEntries() {
        assertFull(de("ein Glas Wasser, ein Espresso, Stimmung 4"),
                   [.hydration(ml: 250), .caffeine(drinkId: "espresso", mg: 63, count: 1), .mood(value: 4)])
    }

    func testThreeKindsInOneSentence() {
        assertFull(en("a bottle of water, no alcohol and I'm sick"),
                   [.hydration(ml: 500), .journal(questionId: "alcohol", yes: false), .activityStatus(id: "sick")])
    }

    // MARK: Mood

    func testNumberedMood() {
        assertFull(de("Stimmung 4"), [.mood(value: 4)])
        assertFull(en("mood 2"), [.mood(value: 2)])
        assertFull(en("my mood is a 5"), [.mood(value: 5)])
        assertFull(de("Laune drei von fünf"), [.mood(value: 3)])
    }

    func testMoodOutOfRangeGivesNothing() {
        XCTAssertEqual(de("Stimmung 9"), .none)
    }

    func testMoodWordsWithCue() {
        assertFull(de("mir geht es gut"), [.mood(value: 4)])
        assertFull(de("ich fühle mich super"), [.mood(value: 5)])
        assertFull(en("I feel terrible"), [.mood(value: 1)])
        assertFull(en("feeling great"), [.mood(value: 5)])
        assertFull(de("Stimmung sehr gut"), [.mood(value: 5)])
    }

    func testMoodWordAloneIsLessCertain() {
        let p = de("schlecht")
        XCTAssertEqual(p.intents, [.mood(value: 2)])
        XCTAssertEqual(p.confidence, 0.75)
    }

    func testNegatedMood() {
        let p = en("I don't feel good")
        XCTAssertEqual(p.intents, [.mood(value: 2)])
        XCTAssertLessThan(p.confidence, 1)
    }

    // MARK: Journal

    func testJournalNoAlcohol() {
        assertFull(de("kein Alkohol"), [.journal(questionId: "alcohol", yes: false)])
        assertFull(en("no alcohol"), [.journal(questionId: "alcohol", yes: false)])
    }

    func testJournalYes() {
        assertFull(de("zwei Bier"), [.journal(questionId: "alcohol", yes: true)])
        assertFull(en("took magnesium"), [.journal(questionId: "magnesium", yes: true)])
        assertFull(de("Sauna"), [.journal(questionId: "sauna", yes: true)])
        assertFull(en("I meditated"), [.journal(questionId: "meditate", yes: true)])
    }

    func testJournalAnswerAfterTopic() {
        assertFull(de("Alkohol: nein"), [.journal(questionId: "alcohol", yes: false)])
        assertFull(en("magnesium yes"), [.journal(questionId: "magnesium", yes: true)])
    }

    func testJournalNegatedAdjective() {
        assertFull(de("nicht gestresst"), [.journal(questionId: "stress", yes: false)])
    }

    func testMagnesiumMilligramsIsNotCaffeine() {
        let p = de("400 mg Magnesium")
        XCTAssertEqual(p.intents, [.journal(questionId: "magnesium", yes: true)])
    }

    // MARK: Status

    func testStatus() {
        assertFull(de("ich bin krank"), [.activityStatus(id: "sick")])
        assertFull(en("I'm injured"), [.activityStatus(id: "injured")])
        assertFull(de("verletzt"), [.activityStatus(id: "injured")])
        assertFull(en("on break"), [.activityStatus(id: "onBreak")])
        assertFull(de("Trainingspause"), [.activityStatus(id: "onBreak")])
        assertFull(de("wieder fit"), [.activityStatus(id: "active")])
    }

    func testStatusNeedsTheWearersStatuses() {
        XCTAssertEqual(UtteranceParser.parse("ich bin krank", locale: "de-DE"), .none)
    }

    // MARK: Weight

    func testGermanWeightDecimalComma() {
        XCTAssertEqual(weightKg(de("82,5 Kilo"))!, 82.5, accuracy: 0.001)
        XCTAssertEqual(de("82,5 Kilo").confidence, 1)
    }

    func testEnglishPounds() {
        XCTAssertEqual(weightKg(en("182 pounds"))!, 182 * 0.45359237, accuracy: 0.001)
    }

    func testBareWeightAfterVerbUsesTheWearersUnit() {
        XCTAssertEqual(weightKg(de("ich wiege 82"))!, 82, accuracy: 0.001)
        var lb = ctx
        lb.weightUnit = "lb"
        XCTAssertEqual(weightKg(en("I weigh 180", lb))!, 180 * 0.45359237, accuracy: 0.001)
        XCTAssertLessThan(en("I weigh 180", lb).confidence, 1)
        XCTAssertTrue(en("I weigh 180", lb).isUsable)
    }

    func testSpokenDecimalWeight() {
        XCTAssertEqual(weightKg(de("Gewicht zweiundachtzig komma fünf Kilo"))!, 82.5, accuracy: 0.001)
        XCTAssertEqual(weightKg(en("weight eighty two point five kg"))!, 82.5, accuracy: 0.001)
    }

    func testImplausibleWeightGivesNothing() {
        XCTAssertEqual(de("ich wiege 5"), .none)
    }

    // MARK: Workout

    func testGermanSets() {
        assertFull(de("3 mal 10 mit 60 Kilo", workout), [.strengthSets(sets: 3, reps: 10, weightKg: 60)])
        assertFull(de("drei Sätze à zehn Wiederholungen mit 50 Kilo", workout),
                   [.strengthSets(sets: 3, reps: 10, weightKg: 50)])
        assertFull(de("dreimal zehn", workout), [.strengthSets(sets: 3, reps: 10, weightKg: nil)])
    }

    func testEnglishSets() {
        assertFull(en("3x10 at 60", workout), [.strengthSets(sets: 3, reps: 10, weightKg: 60)])
        assertFull(en("4 sets of 8 reps at 100 kg", workout), [.strengthSets(sets: 4, reps: 8, weightKg: 100)])
        assertFull(en("3 x 12 bodyweight", workout), [.strengthSets(sets: 3, reps: 12, weightKg: nil)])
    }

    func testSetLoadInPounds() {
        let p = en("5x5 at 135 lb", workout)
        guard case .strengthSets(5, 5, let kg?) = p.intents.first else { return XCTFail("\(p)") }
        XCTAssertEqual(kg, 135 * 0.45359237, accuracy: 0.001)
    }

    func testRepsAlone() {
        assertFull(de("10 Wiederholungen", workout), [.strengthSets(sets: 1, reps: 10, weightKg: nil)])
        assertFull(en("12 reps with 40 kilos", workout), [.strengthSets(sets: 1, reps: 12, weightKg: 40)])
    }

    func testRest() {
        assertFull(de("90 Sekunden Pause", workout), [.rest(seconds: 90)])
        assertFull(en("2 minutes rest", workout), [.rest(seconds: 120)])
        assertFull(de("Pause eineinhalb Minuten", workout), [.rest(seconds: 90)])
        assertFull(en("rest 1 minute 30", workout), [.rest(seconds: 90)])
    }

    func testRestWithoutRestWordIsLessCertain() {
        let p = de("90 Sekunden", workout)
        XCTAssertEqual(p.intents, [.rest(seconds: 90)])
        XCTAssertLessThan(p.confidence, 1)
    }

    func testSetsAndRestInOneSentence() {
        assertFull(de("3 mal 10 mit 60 Kilo und 90 Sekunden Pause", workout),
                   [.strengthSets(sets: 3, reps: 10, weightKg: 60), .rest(seconds: 90)])
    }

    func testRestOutsideWorkoutIsNotRead() {
        XCTAssertEqual(de("90 Sekunden Pause"), .none)
    }

    // MARK: Confidence

    func testUnknownWordsLowerConfidence() {
        let p = de("500 ml Wasser mit Zitronenscheibe und Minzblättern")
        XCTAssertEqual(p.intents, [.hydration(ml: 500)])
        XCTAssertLessThan(p.confidence, 1)
    }

    func testFillerWordsDoNotLowerConfidence() {
        assertFull(de("ich habe gerade 500 ml Wasser getrunken"), [.hydration(ml: 500)])
        assertFull(en("I just had a glass of water"), [.hydration(ml: 250)])
    }

    // MARK: Numbers

    func testNumberReading() {
        let lex = UtteranceLexicon.forLocale("de")
        XCTAssertEqual(lex.numberValue(ofWord: "zweihundertfunfzig"), 250)
        XCTAssertEqual(lex.numberValue(ofWord: "dreiundzwanzig"), 23)
        XCTAssertEqual(lex.numberValue(ofWord: "eintausendzweihundert"), 1200)
        XCTAssertEqual(lex.numberValue(ofWord: "zweieinhalb"), 2.5)
        XCTAssertNil(lex.numberValue(ofWord: "stunde"))
        XCTAssertNil(lex.numberValue(ofWord: "gesund"))
    }

    func testEnglishCompoundNumbers() {
        assertFull(en("two hundred and fifty ml of water"), [.hydration(ml: 250)])
        assertFull(en("twenty five hundred ml water"), [.hydration(ml: 2500)])
    }
}
