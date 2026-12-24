import Foundation
#if canImport(UIKit)
import UIKit
#endif
import SemanticMemory

// The Apple app's side of the coach memory: the index it hands the engine, the engine built over the Repository and
// the device state the indexing pace reads. `CoachSemanticMemory` itself is shared with the Android core.

@MainActor
func coachMemoryIndex() -> any CoachMemoryIndex { CoachSemanticMemory.shared }

extension AICoachEngine {
    /// The app's engine: the Repository's reads and the semantic memory with its embedding model.
    convenience init(repo: Repository, session: URLSession = .shared) {
        self.init(repo: repo, memory: coachMemoryIndex(), session: session)
    }
}

extension CoachSemanticMemory {
    /// Installs the iPhone's reader of battery, charger, low power mode and warmth for `IndexingPace`.
    static func installAppleDeviceConditions() {
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        deviceConditions = { context in
            let device = UIDevice.current
            let charging = device.batteryState == .charging || device.batteryState == .full
            let level = device.batteryLevel < 0 ? nil : Double(device.batteryLevel)
            return IndexingConditions(context: context, isCharging: charging, batteryLevel: level,
                                      isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                      thermal: currentThermal())
        }
        #endif
    }
}
