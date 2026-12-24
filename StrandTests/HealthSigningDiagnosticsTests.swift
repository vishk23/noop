import XCTest
@testable import Strand

/// #2514: a Feather-signed install wrote to Apple Health but showed there without an icon, under
/// Inactive Apps. Certificate signers apply the profile's entitlements verbatim and keep the bundle id,
/// so a seller's profile can sign NOOP as another app. The export now says what the profile grants and
/// whom it was issued for, without printing a team id or anybody's bundle prefix.
final class HealthSigningDiagnosticsTests: XCTestCase {

    private let bundle = "com.noopapp.noopai"

    func testAnExactProfileMatches() {
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.com.noopapp.noopai",
                                                        bundleID: bundle), .exact)
    }

    func testAFullWildcardCoversAnyBundle() {
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.*", bundleID: bundle),
                       .wildcard)
    }

    func testAPartialWildcardCoversOnlyItsPrefix() {
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.com.noopapp.*",
                                                        bundleID: bundle), .wildcard)
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.com.seller.*",
                                                        bundleID: bundle), .mismatch(profileApp: "…*"))
    }

    /// The #2514 shape: a seller's explicit profile, the bundle left as NOOP.
    func testASellersExplicitProfileIsAMismatchAndMasked() {
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.com.seller.health",
                                                        bundleID: bundle), .mismatch(profileApp: "…health"))
    }

    /// A sibling id sharing a prefix is not the same app.
    func testASiblingIdIsNotAMatch() {
        XCTAssertEqual(IOSDiagnostics.profileAppIDMatch(applicationIdentifier: "ABCDE12345.com.noopapp.noopai2",
                                                        bundleID: bundle), .mismatch(profileApp: "…noopai2"))
    }

    func testNoProfileSaysNothing() {
        XCTAssertEqual(IOSDiagnostics.healthSigningLines(entitlements: nil, bundleID: bundle), [])
    }

    /// The lines exactly. No team id and no prefix may appear in them.
    func testTheLinesForAMismatchedHealthProfile() {
        let lines = IOSDiagnostics.healthSigningLines(entitlements: [
            "application-identifier": "ABCDE12345.com.seller.health",
            "com.apple.developer.healthkit": true,
            "com.apple.developer.healthkit.access": [String](),
        ], bundleID: bundle)
        XCTAssertEqual(lines, [
            "Health signing (profile): HealthKit yes, background delivery no",
            "Profile app id: MISMATCH - the profile is issued for …health, this build runs as …noopai",
        ])
        XCTAssertFalse(lines.joined().contains("ABCDE12345"))
        XCTAssertFalse(lines.joined().contains("com.seller"))
    }

    func testTheLinesForAMatchingFullProfile() {
        XCTAssertEqual(IOSDiagnostics.healthSigningLines(entitlements: [
            "application-identifier": "ABCDE12345.com.noopapp.noopai",
            "com.apple.developer.healthkit": true,
            "com.apple.developer.healthkit.background-delivery": true,
        ], bundleID: bundle), [
            "Health signing (profile): HealthKit yes, background delivery yes",
            "Profile app id: matches …noopai",
        ])
    }

    /// A free Apple ID profile: no HealthKit, and the explicit `false` some profiles carry reads as no.
    func testAProfileWithoutHealthKit() {
        XCTAssertEqual(IOSDiagnostics.healthSigningLines(entitlements: [
            "application-identifier": "ABCDE12345.*",
            "com.apple.developer.healthkit": false,
        ], bundleID: bundle), [
            "Health signing (profile): HealthKit no, background delivery no",
            "Profile app id: wildcard, covers …noopai",
        ])
    }

    func testMaskingKeepsOnlyTheLastComponent() {
        XCTAssertEqual(IOSDiagnostics.maskedIdentifier("com.someone.noopai"), "…noopai")
        XCTAssertEqual(IOSDiagnostics.maskedIdentifier("nodots"), "…")
        XCTAssertEqual(IOSDiagnostics.maskedIdentifier(""), "?")
    }
}
