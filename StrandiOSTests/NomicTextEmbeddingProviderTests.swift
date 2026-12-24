#if os(iOS)
import XCTest
@testable import NOOP_Staging

final class NomicTextEmbeddingProviderTests: XCTestCase {
    /// The model is no longer bundled (2026-12-12): the app downloads it once. The test reads the copy that
    /// `Tools/bootstrap-nomic.sh` leaves in the checkout, and skips where the checkout has none.
    func testDownloadedModelLoadsRetrievesAndUnloads() async throws {
        let model = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Vendor/Nomic/Resources")
            .appendingPathComponent(NomicTextEmbeddingProvider.bundledFilename)
            .appendingPathExtension(NomicTextEmbeddingProvider.bundledExtension)
        guard FileManager.default.fileExists(atPath: model.path) else {
            throw XCTSkip("No Nomic model in Vendor/Nomic/Resources; run Tools/bootstrap-nomic.sh")
        }
        let provider = NomicTextEmbeddingProvider(modelURL: model)
        let initiallyLoaded = await provider.isLoaded()
        XCTAssertFalse(initiallyLoaded)

        let longText = Array(repeating: "Schlaf, Erholung und Abendroutine.", count: 500)
            .joined(separator: " ")
        let longVectors = try await provider.embedDocuments([longText])
        let longVector = try XCTUnwrap(longVectors.first)
        XCTAssertEqual(longVector.count, 256)
        let norm = sqrt(longVector.reduce(Float.zero) { $0 + $1 * $1 })
        XCTAssertEqual(norm, 1, accuracy: 0.001)

        let result = try await provider.runRetrievalSelfTest()
        XCTAssertTrue(
            result.passed,
            "Semantic \(result.semanticCorrect)/\(result.total), keyword "
                + "\(result.keywordCorrect)/\(result.total), exact "
                + "\(result.exactQueriesPreserved)"
        )
        let loadedAfterRetrieval = await provider.isLoaded()
        XCTAssertTrue(loadedAfterRetrieval)

        await provider.unload()
        let loadedAfterUnload = await provider.isLoaded()
        XCTAssertFalse(loadedAfterUnload)
    }
}
#endif
