import Foundation

/// The smallest sensible change in total load for one set. A barbell is loaded symmetrically, so its
/// step is two of the smallest available plates; other equipment uses the wearer's configured step.
public enum WeightIncrement {
    public static let barbellEquipmentIds: Set<String> = ["barbell", "ez-bar", "trap-bar", "smith-machine"]
    public static let minimumStepKg = 0.25

    public static func step(equipmentIds: [String], platePairsKg: [Double], fallbackKg: Double) -> Double {
        step(equipmentIds: equipmentIds, platePairsKg: platePairsKg, steps: nil, fallbackKg: fallbackKg)
    }

    /// The one resolver (round-2 plan D.4): the barbell class keeps two of the smallest plates, every other class its
    /// own step from `steps`, else the fallback.
    public static func step(equipmentIds: [String], platePairsKg: [Double], steps: WeightSteps?,
                            fallbackKg: Double) -> Double {
        let fallback = max(minimumStepKg, fallbackKg)
        if !barbellEquipmentIds.isDisjoint(with: equipmentIds) {
            guard let smallest = platePairsKg.filter({ $0 > 0 }).min() else { return steps?.barbellKg ?? fallback }
            return smallest * 2
        }
        let ids = Set(equipmentIds)
        let own: Double? = {
            if ids.contains("dumbbell") { return steps?.dumbbellKg }
            if ids.contains("kettlebell") { return steps?.kettlebellKg }
            if ids.contains("cable") { return steps?.cableKg }
            if ids.contains("machine") || !ids.isDisjoint(with: ["leg-press", "lat-pulldown-machine"]) { return steps?.machineKg }
            return nil
        }()
        return max(minimumStepKg, own ?? fallback)
    }
}

/// The smallest jump each kind of equipment allows, in kg. Nil means the class uses the fallback step.
public struct WeightSteps: Codable, Equatable, Sendable {
    public var barbellKg: Double?
    public var dumbbellKg: Double?
    public var machineKg: Double?
    public var kettlebellKg: Double?
    public var cableKg: Double?

    public init(barbellKg: Double? = nil, dumbbellKg: Double? = nil, machineKg: Double? = nil,
                kettlebellKg: Double? = nil, cableKg: Double? = nil) {
        self.barbellKg = barbellKg; self.dumbbellKg = dumbbellKg; self.machineKg = machineKg
        self.kettlebellKg = kettlebellKg; self.cableKg = cableKg
    }

    /// The defaults: dumbbell 2 kg, machine 5 kg, kettlebell 4 kg, cable 2.5 kg; in pounds 5, 10, 9 and 5 lb.
    public static func defaults(imperial: Bool) -> WeightSteps {
        let lb = 0.45359237
        return imperial
            ? WeightSteps(dumbbellKg: 5 * lb, machineKg: 10 * lb, kettlebellKg: 9 * lb, cableKg: 5 * lb)
            : WeightSteps(dumbbellKg: 2, machineKg: 5, kettlebellKg: 4, cableKg: 2.5)
    }

    public static func decode(_ raw: String?) -> WeightSteps? {
        raw.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(WeightSteps.self, from: $0) }
    }

    public func encoded() -> String? {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return (try? e.encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }
}
