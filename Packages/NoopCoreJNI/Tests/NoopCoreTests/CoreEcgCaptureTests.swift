import XCTest
import WhoopProtocol
import WhoopStore
@testable import NoopCore

/// A whole ECG reading the way Android drives it: every command out, its acknowledgement back, packets, save, stop.
final class CoreEcgCaptureTests: XCTestCase {
    private func ack(_ opcode: Int, _ sequence: Int) -> [UInt8] {
        puffinCommandFrame(cmd: UInt8(opcode), seq: 1, payload: [UInt8(sequence), 1, 1, 0, 0, 0], type: 36)
    }

    private func r17(_ seq: UInt8, progress: UInt8, state: UInt8, result: UInt8, variability: UInt8 = 48) -> [UInt8] {
        let samples = [UInt8](repeating: 1, count: 200)
        return puffinCommandFrame(cmd: 0, seq: 17, payload: [seq, 0, 0, 0, 0, 16, 0, 0, 0, 0, 3, 0x0A, result, state, progress, 0,
                                                             62, 63, variability, 0, 0, 100, 0] + samples, type: 43)
    }

    private func call(_ core: CoreEcgCapture, _ store: WhoopStore, _ event: String, _ extra: [String: Any] = [:], now: Double = 1) async throws -> [String: Any] {
        var args: [String: Any] = ["event": event, "now": now, "wall": 1_761_650_000.0 + now]
        args.merge(extra) { $1 }
        let json = await core.handle(args, store: store)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    private func frame(_ bytes: [UInt8]) -> [String: Any] { ["frame": Data(bytes).base64EncodedString()] }

    /// Answers every command the core asks for; returns the opcodes and the last state.
    private func acknowledgeAll(_ core: CoreEcgCapture, _ store: WhoopStore, _ first: [String: Any]) async throws -> ([Int], [String: Any]) {
        var state = first, opcodes: [Int] = [], sequence = 40
        while let send = state["send"] as? [String: Any], let opcode = send["opcode"] as? Int, let token = send["token"] as? Int {
            opcodes.append(opcode)
            sequence += 1
            let waiting = try await call(core, store, "sent", ["token": token, "sequence": sequence])
            XCTAssertNil(waiting["send"], "the next command waits for the acknowledgement")
            state = try await call(core, store, "frame", frame(ack(opcode, sequence)))
        }
        return (opcodes, state)
    }

    func testAWholeReadingIsSavedAndTheStrapIsSwitchedOff() async throws {
        let store = try await WhoopStore.inMemory()
        let core = CoreEcgCapture()
        let first = try await call(core, store, "begin", ["wrist": "left", "ready": true, "deviceId": "mg", "mayBeRunning": true])
        XCTAssertEqual(first["phase"] as? String, "preparing")
        let (start, waiting) = try await acknowledgeAll(core, store, first)
        XCTAssertEqual(start, [124, 125, 139, 123, 139, 125, 20, 124], "what an earlier reading left on is switched off first")
        XCTAssertEqual(waiting["phase"] as? String, "waiting")
        XCTAssertEqual(waiting["mayBeRunning"] as? Bool, true)

        let active = try await call(core, store, "frame", frame(r17(1, progress: 30, state: 1, result: 0)), now: 5)
        XCTAssertEqual(active["phase"] as? String, "active")
        XCTAssertEqual((active["live"] as? [Int])?.count, 100)
        let verdict = try await call(core, store, "frame", frame(r17(2, progress: 100, state: 2, result: 1)), now: 35)
        XCTAssertEqual(verdict["phase"] as? String, "stopping")
        let (stop, done) = try await acknowledgeAll(core, store, verdict)
        XCTAssertEqual(stop, [124, 125, 139])
        XCTAssertEqual(done["phase"] as? String, "completed")
        XCTAssertEqual(done["mayBeRunning"] as? Bool, false)
        let saved = try await store.ecgReadings()
        XCTAssertEqual(saved.map(\.category), ["sinusRhythm"])
        XCTAssertEqual(saved.first?.id, done["savedReadingId"] as? String)
    }

    func testACommandThatCannotBeSentEndsTheReadingAndKeepsTheWarning() async throws {
        let store = try await WhoopStore.inMemory()
        let core = CoreEcgCapture()
        var state = try await call(core, store, "begin", ["ready": true, "deviceId": "mg"])
        while let token = (state["send"] as? [String: Any])?["token"] as? Int {
            state = try await call(core, store, "sent", ["token": token, "sequence": -1])
        }
        XCTAssertEqual(state["phase"] as? String, "failed")
        XCTAssertEqual(state["failure"] as? String, "The strap did not confirm the start commands.")
        XCTAssertEqual(state["cleanupIncomplete"] as? Bool, true)
        XCTAssertEqual(state["mayBeRunning"] as? Bool, true)
    }

    func testADropNamesTheDropAndSendsNothingMore() async throws {
        let store = try await WhoopStore.inMemory()
        let core = CoreEcgCapture()
        _ = try await call(core, store, "begin", ["ready": true, "deviceId": "mg"])
        let state = try await call(core, store, "disconnected")
        XCTAssertEqual(state["failure"] as? String, "The strap disconnected during the reading.")
        XCTAssertNil(state["send"])
        XCTAssertEqual(state["running"] as? Bool, false)
    }
}
