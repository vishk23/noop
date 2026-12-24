#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// A measure on the curve its years are priced on: ticks that take years off in the area's green, ticks that add
/// them in orange, deeper the further they go. The six-month average the age uses sits below the bar, the last
/// 30 days above it, so the reader sees which way the measure is moving.
struct ForgeDriverScale: View {
    let scale: HealthspanEngine.BarScale
    let sixMonth: Double
    let now: Double?
    let format: (Double) -> String
    /// One slim bar with a single marker and no labels, for a list row.
    var compact = false

    /// Better is always to the right. A measure where lower is better (resting heart rate) is drawn mirrored.
    private var flipped: Bool {
        guard let first = scale.ticks.first?.years, let last = scale.ticks.last?.years else { return false }
        return first < last
    }
    private var ticks: [(value: Double, years: Double)] { flipped ? scale.ticks.reversed() : scale.ticks }
    private func position(_ v: Double) -> Double { flipped ? 1 - scale.position(v) : scale.position(v) }

    var body: some View {
        if compact { slim } else { full }
    }

    private var slim: some View {
        GeometryReader { g in
            let w = g.size.width
            let maxPos = max(0.3, scale.ticks.map(\.years).max() ?? 0)
            let maxNeg = max(0.3, -(scale.ticks.map(\.years).min() ?? 0))
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(0..<ticks.count, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(colour(ticks[i].years, maxPos: maxPos, maxNeg: maxNeg))
                    }
                }
                .frame(height: 10)
                Circle().fill(ForgeColor.text).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(ForgeColor.card, lineWidth: 2))
                    .position(x: min(max(w * position(sixMonth), 6), w - 6), y: g.size.height / 2)
            }
        }
        .frame(height: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(format(sixMonth)))
    }

    private var full: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width
                let n = max(ticks.count, 1)
                let maxPos = max(0.3, scale.ticks.map(\.years).max() ?? 0)
                let maxNeg = max(0.3, -(scale.ticks.map(\.years).min() ?? 0))
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 2) {
                        ForEach(0..<n, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(colour(ticks[i].years, maxPos: maxPos, maxNeg: maxNeg))
                                .frame(height: 12)
                        }
                    }
                    .frame(width: w).offset(y: 30)
                    if let now { marker(now, above: true, width: w) }
                    marker(sixMonth, above: false, width: w)
                }
            }
            .frame(height: 78)
            HStack {
                Text(format(flipped ? scale.range.upperBound : scale.range.lowerBound))
                Spacer()
                Text(format(flipped ? scale.range.lowerBound : scale.range.upperBound))
            }
            .font(ForgeFont.caption).foregroundStyle(ForgeColor.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(format(sixMonth)) \(String(localized: "six-month average"))"
                                 + (now.map { ", \(format($0)) \(String(localized: "now"))" } ?? "")))
    }

    private func colour(_ years: Double, maxPos: Double, maxNeg: Double) -> Color {
        if abs(years) < 0.02 { return ForgeColor.separator }
        return years > 0 ? ForgeColor.effort.opacity(0.3 + 0.7 * min(1, years / maxPos))
                         : ForgeColor.charge.opacity(0.3 + 0.7 * min(1, -years / maxNeg))
    }

    private func marker(_ value: Double, above: Bool, width w: CGFloat) -> some View {
        let x = w * position(value)
        return ZStack {
            Image(systemName: above ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill")
                .font(.system(size: 10)).foregroundStyle(ForgeColor.text)
                .position(x: x, y: above ? 22 : 52)
            HStack(spacing: 4) {
                Text(format(value)).font(.system(.footnote, weight: .semibold)).foregroundStyle(ForgeColor.text)
                Text(above ? String(localized: "now") : String(localized: "six-month average"))
                    .font(ForgeFont.caption).foregroundStyle(ForgeColor.secondary)
            }
            .fixedSize()
            .position(x: min(max(x, 80), w - 80), y: above ? 6 : 68)
        }
    }
}
#endif
