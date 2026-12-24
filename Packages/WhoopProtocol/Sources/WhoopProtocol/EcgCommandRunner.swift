import Foundation

/// Sends one command list one command at a time, each only after the strap acknowledged the last. For a host
/// that cannot suspend inside Swift (Android): it asks for `next`, sends, and reports what happened.
///
/// A start or restart list stops at the first refusal. A cleanup list tries every OFF command and only then
/// reports whether all of them were confirmed.
public struct EcgCommandRunner: Sendable {
    public private(set) var isRunning = false
    private var commands: [EcgControlPlan.Command] = []
    private var index = 0
    private var cleanup = false
    private var allAccepted = true
    private var gate: EcgCommandAcknowledgement?
    private var handedOut = false

    public init() {}

    public mutating func run(_ commands: [EcgControlPlan.Command], cleanup: Bool) {
        self = EcgCommandRunner()
        self.commands = commands
        self.cleanup = cleanup
        isRunning = !commands.isEmpty
    }

    /// The command to send now, once each; nil while one is outstanding.
    public mutating func next() -> (command: EcgControlPlan.Command, cleanup: Bool)? {
        guard isRunning, !handedOut, index < commands.count else { return nil }
        handedOut = true
        return (commands[index], cleanup)
    }

    /// The sequence the command went out with, or nil when the link or a gate refused it. Returns the verdict of
    /// the list once it is decided.
    public mutating func sent(sequence: UInt8?, now: TimeInterval) -> Bool? {
        guard isRunning, handedOut, gate == nil else { return nil }
        guard let sequence else { return settle(false) }
        gate = EcgCommandAcknowledgement(opcode: commands[index].opcode, sequence: sequence, now: now)
        return nil
    }

    public mutating func frame(_ frame: [UInt8], now: TimeInterval) -> Bool? {
        guard let gate, let result = gate.resolve(frame: frame, now: now) else { return nil }
        return settle(result == .accepted)
    }

    public mutating func tick(now: TimeInterval) -> Bool? {
        guard let gate, now >= gate.deadline else { return nil }
        return settle(false)
    }

    /// The link is gone: an unfinished list has failed, whatever was still to be sent.
    public mutating func abort() -> Bool? {
        guard isRunning else { return nil }
        self = EcgCommandRunner()
        return false
    }

    private mutating func settle(_ accepted: Bool) -> Bool? {
        gate = nil
        handedOut = false
        allAccepted = allAccepted && accepted
        index += 1
        if (!accepted && !cleanup) || index == commands.count {
            isRunning = false
            return allAccepted
        }
        return nil
    }
}
