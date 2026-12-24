import Foundation

/// The actual age to the fraction of a year (#115): the whole years since the date of birth plus the share of the year
/// since the last birthday, counted in days of that year. Healthspan reads it, so a 20.5-year-old is compared as 20.5
/// on both phones; every other reader (heart rate zones, calories, the daily analysis) keeps whole years.
public enum ExactAge {
    public static func years(dateOfBirth: Date, now: Date, calendar: Calendar = .current) -> Double {
        let birth = calendar.startOfDay(for: dateOfBirth)
        let today = calendar.startOfDay(for: now)
        let whole = max(0, calendar.dateComponents([.year], from: birth, to: today).year ?? 0)
        guard let last = calendar.date(byAdding: .year, value: whole, to: birth),
              let next = calendar.date(byAdding: .year, value: whole + 1, to: birth) else { return Double(whole) }
        let span = Double(calendar.dateComponents([.day], from: last, to: next).day ?? 365)
        let elapsed = Double(calendar.dateComponents([.day], from: last, to: today).day ?? 0)
        guard span > 0 else { return Double(whole) }
        return Double(whole) + min(1, max(0, elapsed / span))
    }

    /// The exact age from a date of birth in milliseconds since 1970 (how Android hands it over), else `fallback`
    /// (the whole years the host sent) when there is none.
    public static func years(dateOfBirthMillis: Double?, fallback: Double, now: Date = Date()) -> Double {
        guard let ms = dateOfBirthMillis, ms.isFinite, ms != 0 else { return fallback }
        return years(dateOfBirth: Date(timeIntervalSince1970: ms / 1000), now: now)
    }
}
