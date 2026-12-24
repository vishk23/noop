import SwiftUI
import Charts
import StrandDesign
import StrandWatchLink

// MARK: - Small charts of the Today page
//
// Sparklines, the hypnogram, the stage bar and the usual-range band. They draw the phone's series as
// they are: a gap in a trace stays a gap (a line drawn through an unscored hour would invent a value),
// and nothing is smoothed or rescored on the wrist.

/// A trace's points as dated values, split into contiguous runs so a gap breaks the line.
struct TodayTracePoint: Identifiable {
    let id: Int
    let date: Date
    let value: Double
    let run: Int

    static func points(_ trace: WatchStateBundle.Trace) -> [TodayTracePoint] {
        var out: [TodayTracePoint] = []
        var run = 0
        var previousWasGap = false
        for (i, v) in trace.values.enumerated() {
            guard let v else {
                previousWasGap = true
                continue
            }
            if previousWasGap, !out.isEmpty { run += 1 }
            previousWasGap = false
            out.append(TodayTracePoint(id: i, date: trace.start.addingTimeInterval(Double(i) * trace.step),
                                       value: v, run: run))
        }
        return out
    }
}

/// A tile-sized line of a day trace. `domain` fixes the vertical scale (stress has an absolute 0 to 3
/// scale); without it the line spreads over its own range, as heart rate does.
struct TodaySparkline: View {
    let trace: WatchStateBundle.Trace
    var domain: ClosedRange<Double>? = nil
    let color: Color

    var body: some View {
        Canvas { context, size in
            let values = trace.values
            guard values.count > 1 else { return }
            let present = values.compactMap { $0 }
            guard let lo = domain?.lowerBound ?? present.min(), let hi = domain?.upperBound ?? present.max() else { return }
            let span = max(hi - lo, 0.0001)
            let stepX = size.width / CGFloat(values.count - 1)
            var path = Path()
            var drawing = false
            for (i, v) in values.enumerated() {
                guard let v else {
                    drawing = false
                    continue
                }
                let f = min(max((v - lo) / span, 0), 1)
                let p = CGPoint(x: CGFloat(i) * stepX, y: size.height - CGFloat(f) * size.height)
                if drawing { path.addLine(to: p) } else { path.move(to: p) }
                drawing = true
            }
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// A full-width chart of a day trace (stress, heart rate) with hour marks.
struct TodayTraceChart: View {
    let trace: WatchStateBundle.Trace
    let color: Color
    var yDomain: ClosedRange<Double>? = nil
    /// A dashed reference line (the high-stress floor).
    var threshold: Double? = nil
    let valueLabel: String

    var body: some View {
        let points = TodayTracePoint.points(trace)
        let timeLabel = String(localized: "Time")
        let seriesLabel = "run"
        let chart = Chart {
            ForEach(points) { p in
                LineMark(x: .value(timeLabel, p.date), y: .value(valueLabel, p.value),
                         series: .value(seriesLabel, p.run))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let threshold {
                RuleMark(y: .value(valueLabel, threshold))
                    .foregroundStyle(ForgeWatchPalette.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(ForgeWatchPalette.hairline)
                AxisValueLabel(format: .dateTime.hour())
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel().foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
        return Group {
            if let yDomain {
                chart.chartYScale(domain: yDomain)
            } else {
                chart
            }
        }
    }
}

/// Last night's stages as a hypnogram: awake on top, deep at the bottom, one bar per stretch.
struct TodayHypnogram: View {
    let segments: [WatchStateBundle.SleepSegment]

    private static let rows = ["awake", "rem", "light", "deep"]

    var body: some View {
        Canvas { context, size in
            guard let start = segments.map(\.start).min(), let end = segments.map(\.end).max(),
                  end > start else { return }
            let span = end.timeIntervalSince(start)
            let rowHeight = size.height / CGFloat(Self.rows.count)
            for seg in segments {
                let row = Self.rows.firstIndex(of: seg.stage) ?? 2
                let x0 = CGFloat(seg.start.timeIntervalSince(start) / span) * size.width
                let x1 = CGFloat(seg.end.timeIntervalSince(start) / span) * size.width
                let rect = CGRect(x: x0, y: CGFloat(row) * rowHeight + 1, width: max(1, x1 - x0),
                                  height: rowHeight - 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                             with: .color(ForgeWatchPalette.sleepStage(seg.stage)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The night's stage minutes as one stacked bar (deep, REM, light), as the phone reported them.
struct TodayStageBar: View {
    let sleep: FitnessWidgetSnapshot.Sleep

    var body: some View {
        let parts: [(key: String, minutes: Double)] = [("deep", sleep.deepMin ?? 0), ("rem", sleep.remMin ?? 0),
                                                       ("light", sleep.lightMin ?? 0)]
        let total = parts.reduce(0) { $0 + $1.minutes }
        GeometryReader { geo in
            HStack(spacing: 1) {
                if total > 0 {
                    ForEach(parts, id: \.key) { part in
                        Rectangle()
                            .fill(ForgeWatchPalette.sleepStage(part.key))
                            .frame(width: max(0, geo.size.width * CGFloat(part.minutes / total) - 1))
                    }
                } else {
                    Rectangle().fill(ForgeWatchPalette.track)
                }
            }
        }
        .frame(height: 5)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// A value against the wearer's usual range: the band in the data colour's shade, the value as a dot.
/// The scale is the band widened by half its width on each side, so the band always sits in the middle.
struct TodayBandBar: View {
    let value: Double?
    let usual: FitnessWidgetSnapshot.Usual
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let width = max(usual.high - usual.low, 1)
            let lo = usual.low - width / 2
            let hi = usual.high + width / 2
            let x: (Double) -> CGFloat = { v in
                CGFloat(min(max((v - lo) / (hi - lo), 0), 1)) * geo.size.width
            }
            ZStack(alignment: .leading) {
                Capsule().fill(ForgeWatchPalette.track).frame(height: 4)
                Capsule().fill(color.opacity(0.45))
                    .frame(width: max(2, x(usual.high) - x(usual.low)), height: 4)
                    .offset(x: x(usual.low))
                if let value {
                    Circle().fill(color)
                        .frame(width: 9, height: 9)
                        .offset(x: x(value) - 4.5)
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

/// Seven small bars (Effort of the week, or one score row of the trend), today last.
struct TodayWeekBars: View {
    struct Bar: Identifiable {
        let id: Int
        let letter: String
        /// 0 to 100; nil draws an empty slot.
        let value: Double?
    }

    let bars: [Bar]
    let color: Color
    var height: CGFloat = 44

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(bars) { bar in
                VStack(spacing: 2) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(ForgeWatchPalette.track)
                        if let v = bar.value {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(color)
                                .frame(height: max(2, height * CGFloat(min(max(v / 100, 0), 1))))
                        }
                    }
                    .frame(height: height)
                    Text(bar.letter)
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(bar.id == bars.count - 1 ? ForgeWatchPalette.primaryText
                                                                  : ForgeWatchPalette.tertiaryText)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}
