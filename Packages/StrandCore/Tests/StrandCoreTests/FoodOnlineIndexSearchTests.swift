import XCTest
@testable import StrandCore

/// The search index stands in when the classic search is unavailable (`FoodOnline.search`).
final class FoodOnlineIndexSearchTests: XCTestCase {
    private func items(_ url: URL?) throws -> [String: String] {
        let components = try XCTUnwrap(url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        return Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    func testOneCountryIsAFilterOnTheIndex() throws {
        let q = try items(FoodOnline.indexSearchURL("tomate frito", countries: ["spain"], language: "es-ES"))
        XCTAssertEqual(q["q"], "tomate frito countries:\"en:spain\"")
        XCTAssertEqual(q["langs"], "es")
        XCTAssertEqual(q["fields"], "code")
    }

    func testSeveralCountriesAreOneOrGroup() throws {
        let q = try items(FoodOnline.indexSearchURL("tomate", countries: ["spain", "portugal"], language: "es"))
        XCTAssertEqual(q["q"], "tomate (countries:\"en:spain\" OR countries:\"en:portugal\")")
    }

    func testQuerySyntaxTypedByTheWearerStaysWords() throws {
        let q = try items(FoodOnline.indexSearchURL("brand:\"x\" (tomate)", countries: [], language: "es"))
        XCTAssertEqual(q["q"], "brand x tomate")
        XCTAssertNil(FoodOnline.indexSearchURL("::", countries: ["spain"], language: "es"), "nothing left to search")
    }

    func testTheProductsRequestAsksForTheCodesWithTheSearchFields() throws {
        let q = try items(FoodOnline.productsURL(codes: ["8410095007013", "24050647"], language: "es"))
        XCTAssertEqual(q["code"], "8410095007013,24050647")
        XCTAssertEqual(q["page_size"], "2")
        XCTAssertTrue(q["fields"]?.contains("nutriments") == true)
        XCTAssertTrue(q["fields"]?.contains("product_name_es") == true)
        XCTAssertNil(FoodOnline.productsURL(codes: [], language: "es"))
    }
}
