import Foundation
import StrandAnalytics

/// The quiet line under a measure that says how much stored data stands behind it. The count and the choice
/// between a count and weeks are the core's (`DataBasis`); only the words are here, shared by Trends and All
/// measures so the two pages phrase the same basis the same way.
enum DataBasisWording {

    /// "42 nights behind this", "Measured in 18 of 26 weeks", "No nights yet".
    static func line(_ basis: DataBasis, key: String) -> String {
        let nightly = DataBasis.isNightly(key: key)
        switch basis.phrase {
        case .nothingYet:
            return nightly ? String(localized: "No nights yet") : String(localized: "Nothing measured yet")
        case .count(let n):
            if nightly {
                return n == 1 ? String(localized: "1 night behind this")
                    : String(localized: "\(n) nights behind this")
            }
            return n == 1 ? String(localized: "1 day behind this")
                : String(localized: "\(n) days behind this")
        case .weeks(let measured, let of):
            return String(localized: "Measured in \(measured) of \(of) weeks")
        }
    }

    /// The empty state of a measure with nothing stored: what is missing and when it fills.
    static func emptyState(key: String) -> String {
        DataBasis.isNightly(key: key)
            ? String(localized: "No nights yet. This fills after the first night with the strap.")
            : String(localized: "Nothing measured yet. This fills after the first day with readings.")
    }
}
