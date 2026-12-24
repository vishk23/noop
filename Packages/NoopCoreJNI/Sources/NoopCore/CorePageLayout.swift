import Foundation
import StrandCore

/// A page's arrangement for Android (`page.layout.*`, package 9; Training since #96), through `PageSectionLayout`, the
/// rule the iPhone reads, so both phones order, fill in and hide sections the same way. No store: Android keeps the
/// two lists in its preferences under the page's keys and sends them as `order` and `hidden` (string arrays), with
/// `page` (`sleep`, `training` or `health`).
///
/// - `page.layout.resolve`: the stored lists read back.
/// - `page.layout.move`: `section` dropped on `onto`, taking its place.
/// - `page.layout.step`: `section` one place `earlier` (a boolean) or later among the shown sections.
/// - `page.layout.hide`: `section` hidden or shown (`hidden_`, a boolean).
///
/// Each answers `{order, hidden, visible, isDefault, orderKey, hiddenKey}`.
enum CorePageLayout {
    static func run(_ op: String, _ args: [String: Any]) -> String? {
        guard op.hasPrefix("page.layout.") else { return nil }
        guard let page = (args["page"] as? String).flatMap(ArrangeablePage.init(rawValue:)) else {
            return #"{"error":"page"}"#
        }
        var layout = PageSectionLayout.resolve(page, order: args["order"] as? [String], hidden: args["hidden"] as? [String])
        let section = args["section"] as? String ?? ""
        switch op {
        case "page.layout.resolve":
            break
        case "page.layout.move":
            layout.move(section, onto: args["onto"] as? String ?? "")
        case "page.layout.step":
            if (args["earlier"] as? Bool) ?? true { layout.moveEarlier(section) } else { layout.moveLater(section) }
        case "page.layout.hide":
            layout.setHidden(section, (args["hidden_"] as? Bool) ?? true)
        default:
            return nil
        }
        return CoreRead.json(Wire(order: layout.storedOrder, hidden: layout.storedHidden, visible: layout.visible,
                                  isDefault: layout.isDefault, orderKey: page.orderKey, hiddenKey: page.hiddenKey))
    }

    private struct Wire: Encodable {
        let order: [String]
        let hidden: [String]
        let visible: [String]
        let isDefault: Bool
        let orderKey: String
        let hiddenKey: String
    }
}
