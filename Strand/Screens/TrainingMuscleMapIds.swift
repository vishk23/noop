import MuscleMap

/// The catalogue's muscle ids on the drawn figure's muscles, and a share per muscle scaled to the
/// largest. One mapping for every picture of the body, the phone's and the watch's (this file is
/// compiled into the watch app unchanged).
enum TrainingMuscleMapIds {
    static func muscle(_ id: String) -> Muscle? {
        switch id {
        case "chest": return .chest
        case "upper_chest": return .upperChest
        case "lower_chest": return .lowerChest
        case "serratus": return .serratus
        case "front_delts": return .frontDeltoid
        case "side_delts": return .deltoids
        case "rear_delts": return .rearDeltoid
        case "rotator_cuff": return .rotatorCuff
        case "triceps": return .triceps
        case "biceps": return .biceps
        case "forearms": return .forearm
        case "lats", "upper_back": return .upperBack
        case "rhomboids": return .rhomboids
        case "traps": return .trapezius
        case "upper_traps": return .upperTrapezius
        case "lower_traps": return .lowerTrapezius
        case "lower_back": return .lowerBack
        case "abdominals": return .abs
        case "upper_abs": return .upperAbs
        case "lower_abs": return .lowerAbs
        case "obliques": return .obliques
        case "quadriceps": return .quadriceps
        case "inner_quadriceps": return .innerQuad
        case "outer_quadriceps": return .outerQuad
        case "hamstrings": return .hamstring
        case "glutes", "abductors": return .gluteal
        case "hip_flexors": return .hipFlexors
        case "adductors": return .adductors
        case "calves": return .calves
        case "tibialis": return .tibialis
        case "neck": return .neck
        default: return nil
        }
    }

    static func intensities(_ values: [String: Double]) -> [MuscleIntensity] {
        let maximum = max(0.01, values.values.max() ?? 0.01)
        var merged: [Muscle: Double] = [:]
        for (key, value) in values {
            guard let muscle = muscle(key) else { continue }
            merged[muscle] = max(merged[muscle] ?? 0, value / maximum)
        }
        return merged.map { MuscleIntensity(muscle: $0.key, intensity: $0.value) }
    }
}
