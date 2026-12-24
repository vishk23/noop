import Foundation
import SemanticMemory

/// The coach memory on Android (2026-12-12): the same `CoachSemanticMemory` the iPhone runs, driven by Kotlin. Kotlin
/// hands in the device state (charger, battery, power saver, warmth) before each run, installs the embedding model once
/// its file is on the device, and starts the nightly and daily runs from WorkManager.
@MainActor
enum CoreCoachMemory {
    /// The device state Kotlin last reported; the pace rule reads it through `CoachSemanticMemory.deviceConditions`.
    private static var reported = (charging: false, battery: Double?.none, lowPower: false,
                                   thermal: IndexingConditions.Thermal.nominal)

    private struct Kind: Encodable { var label: String; var indexed: Int; var pending: Int }
    private struct Status: Encodable {
        var enabled: Bool
        var keepReady: Bool
        var hasModel: Bool
        var modelLoaded: Bool
        var indexing: Bool
        var indexed: Int
        var pending: Int
        var percent: Int
        var paused: String?
        var pausedText: String?
        var chatLine: String?
        var lastNightRun: Double?
        var kinds: [Kind]
    }

    static func run(_ op: String, args: [String: Any], coach: AICoachEngine) async -> String {
        let memory = CoachSemanticMemory.shared
        installConditionsReader()
        switch op {
        case "coach.semantic.status":
            return CoreRead.json(status(memory))
        case "coach.semantic.removeModel":
            // The wearer deleted the model file: the memory stops using it.
            await memory.uninstallModel()
            return #"{"ok":true}"#
        case "coach.semantic.installModel":
            #if canImport(llama)
            guard let path = args["path"] as? String, FileManager.default.fileExists(atPath: path) else {
                return #"{"ok":false}"#
            }
            await memory.install(provider: NomicTextEmbeddingProvider(modelURL: URL(fileURLWithPath: path)))
            return #"{"ok":true}"#
            #else
            return #"{"ok":false}"#
            #endif
        case "coach.semantic.setEnabled":
            memory.isEnabled = args["on"] as? Bool ?? true
            if memory.isEnabled { await coach.prepareSemanticMemory() } else { await memory.deleteIndex() }
            return CoreRead.json(status(memory))
        case "coach.semantic.setKeepReady":
            memory.keepReady = args["on"] as? Bool ?? false
            return CoreRead.json(status(memory))
        case "coach.semantic.conditions":
            report(args)
            return #"{"ok":true}"#
        case "coach.semantic.run":
            // Blocks until the backlog is empty, the pace rule stops it or `coach.semantic.stop` cancels it.
            report(args)
            let context: IndexingConditions.Context
            switch args["context"] as? String {
            case "night": context = .chargingWindow
            case "user": context = .userStarted
            default: context = .foreground
            }
            await coach.performSemanticMemoryMaintenance(limit: nil, context: context)
            return CoreRead.json(status(memory))
        case "coach.semantic.stop", "coach.semantic.background":
            if let seq = (args["seq"] as? NSNumber)?.intValue { lastBackgroundSeq = max(lastBackgroundSeq, seq) }
            await coach.semanticMemoryAppWentToBackground()
            return #"{"ok":true}"#
        case "coach.semantic.active":
            // Kotlin numbers its front and back calls on the main thread but sends them from two threads: an "active"
            // older than the last "background" arrived late, and the app is already gone again.
            if let seq = (args["seq"] as? NSNumber)?.intValue, seq < lastBackgroundSeq { return #"{"ok":true}"# }
            report(args)
            await coach.semanticMemoryAppBecameActive()
            return #"{"ok":true}"#
        default:
            return #"{"error":"unknown"}"#
        }
    }

    /// The number of the last "background" call Kotlin made, see `coach.semantic.active`.
    private static var lastBackgroundSeq = 0

    private static func report(_ args: [String: Any]) {
        if let charging = args["charging"] as? Bool { reported.charging = charging }
        if let battery = args["battery"] as? NSNumber { reported.battery = battery.doubleValue }
        if let lowPower = args["lowPower"] as? Bool { reported.lowPower = lowPower }
        if let thermal = (args["thermal"] as? NSNumber)?.intValue {
            // Android's PowerManager thermal status: 0 none, 1 light, 2 moderate, 3 severe and above.
            reported.thermal = thermal >= 3 ? .serious : thermal == 2 ? .fair : .nominal
        }
    }

    private static var readerInstalled = false
    private static func installConditionsReader() {
        guard !readerInstalled else { return }
        readerInstalled = true
        CoachSemanticMemory.deviceConditions = { context in
            IndexingConditions(context: context, isCharging: reported.charging, batteryLevel: reported.battery,
                               isLowPowerMode: reported.lowPower, thermal: reported.thermal)
        }
    }

    private static func status(_ memory: CoachSemanticMemory) -> Status {
        let kinds = SemanticSourceKind.allCases.compactMap { kind -> Kind? in
            guard let count = memory.kindCounts[kind], count.indexed + count.pending > 0 else { return nil }
            return Kind(label: CoachSemanticMemory.kindLabel(kind), indexed: count.indexed, pending: count.pending)
        }
        return Status(enabled: memory.isEnabled, keepReady: memory.keepReady, hasModel: memory.hasModel,
                      modelLoaded: memory.status.isModelLoaded, indexing: memory.isIndexing,
                      indexed: memory.status.indexedDocuments, pending: memory.status.pendingDocuments,
                      percent: memory.status.completionPercentage,
                      paused: memory.pausedReason?.rawValue,
                      pausedText: memory.pausedReason.map(CoachSemanticMemory.pauseText),
                      chatLine: memory.chatStatusLine,
                      lastNightRun: memory.lastNightRunAt?.timeIntervalSince1970,
                      kinds: kinds)
    }
}
