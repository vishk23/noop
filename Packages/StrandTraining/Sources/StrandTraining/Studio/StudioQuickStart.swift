import Foundation

// MARK: - Training Studio: quick start (round-2 plan B.4.3)
//
// Days a week and minutes a day give a whole week: the wearer's own best weekdays (`adherenceByWeekday`, personal
// estimates only), spaced a day apart where the count allows, or fixed defaults; start times from the wearer's usual
// start per weekday. Every card of the full path stays: "Adjust" opens it with this week filled in.
//
// Analysis migration required: no.

extension StudioAvailability {
    /// The fixed weekdays for a count without the wearer's own pattern.
    static func quickDefaults(_ days: Int) -> [TrainingWeekday] {
        switch days {
        case ...2: return [.tuesday, .saturday]
        case 3: return [.monday, .wednesday, .saturday]
        case 4: return [.monday, .tuesday, .thursday, .saturday]
        case 5: return [.monday, .tuesday, .thursday, .friday, .sunday]
        default: return Array(TrainingWeekday.allCases.prefix(min(days, 7)))
        }
    }

    /// A week of `days` days at `minutes` each.
    public static func quick(days: Int, minutes: Int, profile: AthleteProfile) -> StudioAvailability {
        let count = min(max(days, 1), 7)
        let own = profile.adherenceByWeekday.filter { $0.value.basis != .population }
        var picked: [TrainingWeekday] = []
        if own.count >= count {
            let ranked = own.sorted { a, b in
                a.value.value != b.value.value ? a.value.value > b.value.value : a.key.rawValue < b.key.rawValue
            }.map(\.key)
            // Best first, a day apart where possible; the rest fill in by rank.
            func apart(_ d: TrainingWeekday) -> Bool {
                picked.allSatisfy { let gap = abs($0.rawValue - d.rawValue); return gap > 1 && gap < 6 }
            }
            for d in ranked where picked.count < count && apart(d) { picked.append(d) }
            for d in ranked where picked.count < count && !picked.contains(d) { picked.append(d) }
        } else {
            picked = quickDefaults(count)
        }
        return StudioAvailability(days: picked.map {
            Day(weekday: $0, minutes: max(10, minutes), preferredStart: profile.usualStartByWeekday[$0])
        })
    }
}
