import XCTest
@testable import Strand

final class HealthConnectionPolicyTests: XCTestCase {
    func testAnAskedButNeverDecidedInstallIsNotConnected() {
        XCTAssertFalse(HealthConnectionPolicy.resumes(anyWriteGranted: false, everyWriteUndecided: true, askedBefore: true))
        XCTAssertFalse(HealthConnectionPolicy.requestConnects(everyWriteUndecided: true))
    }

    func testAReadOnlyDecisionStaysConnected() {
        // Every write declined: decided, so the reads may have been allowed.
        XCTAssertTrue(HealthConnectionPolicy.resumes(anyWriteGranted: false, everyWriteUndecided: false, askedBefore: true))
        XCTAssertTrue(HealthConnectionPolicy.requestConnects(everyWriteUndecided: false))
    }

    func testOneGrantedWriteResumesEvenWithoutARecord() {
        XCTAssertTrue(HealthConnectionPolicy.resumes(anyWriteGranted: true, everyWriteUndecided: false, askedBefore: false))
        XCTAssertFalse(HealthConnectionPolicy.resumes(anyWriteGranted: false, everyWriteUndecided: false, askedBefore: false))
    }

    func testADisconnectedWearerStaysDisconnectedUntilConnectingAgain() throws {
        // The grant outlives the disconnect, because iOS lets no app give it back.
        XCTAssertFalse(HealthConnectionPolicy.resumes(anyWriteGranted: true, everyWriteUndecided: false,
                                                      askedBefore: true, disconnected: true))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HealthConnectionPolicyTests.\(UUID().uuidString)"))
        XCTAssertFalse(HealthConnectionPolicy.isDisconnected(in: defaults))
        HealthConnectionPolicy.setDisconnected(true, in: defaults)
        XCTAssertTrue(HealthConnectionPolicy.isDisconnected(in: defaults))
        HealthConnectionPolicy.setDisconnected(false, in: defaults)
        XCTAssertFalse(HealthConnectionPolicy.isDisconnected(in: defaults))
    }

    func testUndecidedTypesAskOnceALaunchAndOnlyOnScreen() {
        func asks(_ foreground: Bool, _ changed: Bool, _ undecided: Bool, _ asked: Bool) -> Bool {
            HealthConnectionPolicy.asksAgain(inForeground: foreground, typeListChanged: changed,
                                             healthReportsUndecided: undecided, askedThisLaunch: asked)
        }
        XCTAssertTrue(asks(true, false, true, false))
        XCTAssertFalse(asks(true, false, true, true))
        XCTAssertFalse(asks(false, true, true, false))
        XCTAssertTrue(asks(true, true, false, true))
        XCTAssertFalse(asks(true, false, false, false))
    }

    func testOnlyASignatureWithoutHealthCountsAsMissing() {
        XCTAssertTrue(HealthConnectionPolicy.signatureLacksHealth(
            errorText: "Missing com.apple.developer.healthkit entitlement."))
        XCTAssertFalse(HealthConnectionPolicy.signatureLacksHealth(errorText: "Authorization not determined"))
    }
}
