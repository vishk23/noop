import XCTest
@testable import StrandCore
import WhoopStore

final class JournalCleanupTests: XCTestCase {

    private let wordings = ["Mit dem Hund gegangen?", "Gereizt gewesen?", "Walked the dog?", "Ein Zinkpräparat eingenommen?",
                            "Glycin genommen?", "Lieblingsfarbe?"]

    func testPromptCarriesTheCatalogueAndTheNumberedWordings() {
        let prompt = JournalCleanup.prompt(wordings: wordings, languageTag: "de")
        XCTAssertTrue(prompt.contains("magnesium | Magnesium | supplements | yes/no, amount in mg"))
        XCTAssertTrue(prompt.contains("mood | Mood | mind | scale 1 to 5"))
        XCTAssertTrue(prompt.contains("1. Mit dem Hund gegangen?"))
        XCTAssertTrue(prompt.contains("6. Lieblingsfarbe?"))
    }

    func testOnlyCheckedLinesSurvive() throws {
        let reply = """
        MAP 2 tension high
        NEW 1 life - - | Mit dem Hund gegangen | Walked the dog
        SAME 3 1
        MAP 4 zinc
        NEW 5 supplements amount,time g | Glycin | Glycine
        SKIP 6
        MAP 7 sauna
        MAP 4 magnesium
        MAP 2 sauna high
        Some prose the model should not write.
        """
        let s = try XCTUnwrap(JournalCleanup.parse(reply, wordings: wordings, languageTag: "de"))
        XCTAssertEqual(s.map(\.action), ["new", "map", "new", "map", "new", "skip"])
        XCTAssertEqual(s[1].behaviourId, "tension")
        XCTAssertEqual(s[1].qualifier, "high")
        XCTAssertEqual(s[2].wording, "Walked the dog?")
        XCTAssertEqual(s[2].sameAs, "Mit dem Hund gegangen?")
        XCTAssertEqual(s[2].own?.name, "Mit dem Hund gegangen")
        XCTAssertEqual(s[3].behaviourId, "zinc", "the first line for a number wins")
        XCTAssertEqual(s[4].own?.captures, ["amount", "time"])
        XCTAssertEqual(s[4].own?.unit, "g")
        XCTAssertEqual(s[0].own?.captures, [])
        XCTAssertNil(s[0].own?.unit)

        XCTAssertNil(JournalCleanup.parse("I think these are all fine.", wordings: wordings, languageTag: "de"))
        XCTAssertEqual(JournalCleanup.parse("  ", wordings: wordings, languageTag: "de"), [])
        XCTAssertNil(JournalCleanup.parse("MAP 1 mood", wordings: wordings, languageTag: "de"), "a feeling needs its end")
        XCTAssertNil(JournalCleanup.parse("MAP 1 nonsense_id", wordings: wordings, languageTag: "de"))
    }

    func testApplyDecidesEveryWordingAndCreatesAGroupOnce() async throws {
        let store = try await WhoopStore.inMemory()
        let s = try XCTUnwrap(JournalCleanup.parse("""
        NEW 1 life - - | Mit dem Hund gegangen | Walked the dog
        SAME 3 1
        MAP 2 tension high
        SKIP 6
        """, wordings: wordings, languageTag: "de"))
        let n = try await JournalCleanup.apply(store: store, suggestions: s, languageTag: "de")
        XCTAssertEqual(n, 4)
        let resolver = await JournalAnswers.resolver(store: store)
        guard case .behaviour(let a, nil) = resolver.resolve("Mit dem Hund gegangen?"),
              case .behaviour(let b, nil) = resolver.resolve("Walked the dog?") else { return XCTFail("not decided") }
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.hasPrefix("custom."))
        XCTAssertEqual(resolver.resolve("Gereizt gewesen?"), .behaviour("tension", .high))
        XCTAssertEqual(resolver.resolve("Lieblingsfarbe?"), .ignored)
        let customs = try await store.journalBehaviourSettings().filter(\.custom)
        XCTAssertEqual(customs.count, 1)
    }

    func testAssistant() {
        XCTAssertEqual(JournalCleanup.parseAssistant("ENTRY supplements | amount,time | g | evening | daily | Glycin"),
                       .own(.init(name: "Glycin", category: "supplements", captures: ["amount", "time"], unit: "g",
                                  section: "daily", askWhen: "evening")))
        XCTAssertEqual(JournalCleanup.parseAssistant("CATALOGUE magnesium"), .catalogue("magnesium"))
        XCTAssertNil(JournalCleanup.parseAssistant("CATALOGUE mood"))
        XCTAssertNil(JournalCleanup.parseAssistant("ENTRY nowhere | - | - | morning | daily | X"))
        XCTAssertNil(JournalCleanup.parseAssistant("Sure! Here is your entry."))
        XCTAssertTrue(JournalCleanup.assistantPrompt("I take glycine", languageTag: "de").contains("Sentence: I take glycine"))
    }
}
