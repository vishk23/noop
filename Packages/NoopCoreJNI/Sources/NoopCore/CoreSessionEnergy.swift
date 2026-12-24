import Foundation
import StrandAnalytics
import StrandCore

/// `workout.energy`: the calories Android stores with a workout it just recorded, priced as the iPhone prices its own
/// (`LiveSessionEnergy`). The body data and the basal formula cross as every energy read sends them
/// (`CoreGoalEnergy.settings`), so the session and the day it belongs to are priced on one profile.
enum CoreSessionEnergy {
    /// `hr` as `[[ts, bpm], …]`, `sport`, `startTs`, `restingHR` and `distanceM` where known. `kcal` is null when the
    /// session cannot be priced, which the caller stores as no figure.
    static func run(_ args: [String: Any], reader: StoreReader) async -> String {
        CoreRead.json(["kcal": await kcal(args, reader: reader)])
    }

    static func kcal(_ args: [String: Any], reader: StoreReader) async -> Double? {
        guard let profile = CoreGoalEnergy.settings(args).energyProfile,
              let startTs = (args["startTs"] as? NSNumber)?.intValue else { return nil }
        return await LiveSessionEnergy.kcal(
            CoreMath.hrSeries(args["hr"]), sport: args["sport"] as? String ?? "", startTs: startTs, profile: profile,
            restingHR: (args["restingHR"] as? NSNumber)?.doubleValue,
            distanceM: (args["distanceM"] as? NSNumber)?.doubleValue,
            store: reader.store, deviceId: reader.activeDeviceId)
    }
}
