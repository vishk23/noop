import Foundation

/// Equipment profiles and "other equipment today" (Training Load plan Q73): three fixed places (gym, home, away), each
/// holding a saved equipment selection, so switching between them needs no typing; and a one-day override that makes
/// another place's equipment count for today only. The plan builder, the swap suggestions and the exercise library all
/// read the one effective selection (`effective`), on both platforms.
///
/// Analysis migration required: no. A setting (`settingsKey`, in the backup), nothing derived is stored.
public struct EquipmentProfiles: Codable, Equatable, Sendable {
    public enum Place: String, Codable, CaseIterable, Sendable { case gym, home, away }

    public static let settingsKey = "training.equipmentProfiles"

    /// Saved selections by place.
    public var saved: [String: [String]] = [:]
    /// Today's other place and the day it was chosen for; it lapses at midnight by itself.
    public var todayPlace: Place?
    public var todayDay: String?

    public init() {}

    public static func decode(_ raw: String?) -> EquipmentProfiles {
        guard let raw, let data = raw.data(using: .utf8),
              let p = try? JSONDecoder().decode(EquipmentProfiles.self, from: data) else { return EquipmentProfiles() }
        return p
    }

    public func encode() -> String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    public func equipment(_ place: Place) -> Set<String>? { saved[place.rawValue].map { Set($0.map { $0.lowercased() }) } }

    /// The place whose equipment counts today instead of the usual selection, nil when none was chosen for today.
    public func override(on today: String) -> Place? { todayDay == today ? todayPlace : nil }

    /// The equipment in effect on `today`: today's other place when it has a saved selection, else the usual one.
    public func effective(usual: Set<String>, today: String) -> Set<String> {
        if let place = override(on: today), let set = equipment(place) { return set }
        return usual
    }
}
