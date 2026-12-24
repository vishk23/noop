import Foundation

extension DailyAnalysis {
    /// The namespaces whose workouts a detected bout is checked against before it is dropped as a duplicate and its
    /// measurements are copied onto the logged session (#107, #510): the strap's own id, which holds imported WHOOP
    /// rows and the wearer's manual and re-labelled ones, and both phone namespaces. The Android pass this was ported
    /// from read `health-connect` as well; the port named `apple-health` alone, so a bout over a Health Connect
    /// session was neither dropped nor copied onto it.
    nonisolated static func detectorRealWorkoutNamespaces(deviceId: String) -> [String] {
        [deviceId] + PhoneHealthReads.sources
    }

    /// The namespace a colliding row is written back under when the bout's measurements are copied onto it. A
    /// `WorkoutRow` carries no device id, so the namespace is recovered from its source: a phone import lives under
    /// its phone namespace (either Apple Health spelling, or Health Connect), everything else under the strap's id.
    nonisolated static func detectorRealWorkoutOwner(source: String, deviceId: String) -> String {
        WorkoutSource.removableImport(source) ?? deviceId
    }
}
