import WidgetKit
import SwiftUI
import AppIntents
import StrandDesign
import StrandWatchLink

// MARK: - The metric complications
//
// One view draws every metric in every accessory family, so the fixed complications (Rest, Effort, HRV,
// Water, Next session, Stress), the configurable one and the Smart Stack card show a value the same way.
// Charge and Goal keep their own richer views (NOOPWatchComplication.swift) and are reused here.

/// What a complication can show; the configurable complication lets the wearer pick one.
enum ComplicationMetric: String, AppEnum, CaseIterable {
    case charge, effort, rest, hrv, heartRate, water, nextSession, stress, goal

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let caseDisplayRepresentations: [ComplicationMetric: DisplayRepresentation] = [
        .charge: "Charge", .effort: "Effort", .rest: "Rest", .hrv: "HRV", .heartRate: "Heart rate", .water: "Water",
        .nextSession: "Next session", .stress: "Stress", .goal: "Goal",
    ]

    /// The metric's name, from this extension's string catalog.
    var resource: LocalizedStringResource {
        switch self {
        case .charge: return "Charge"
        case .effort: return "Effort"
        case .rest: return "Rest"
        case .hrv: return "HRV"
        case .heartRate: return "Heart rate"
        case .water: return "Water"
        case .nextSession: return "Next session"
        case .stress: return "Stress"
        case .goal: return "Goal"
        }
    }

    var title: String { String(localized: resource) }

    var symbol: String {
        switch self {
        case .charge: return "bolt.heart.fill"
        case .effort: return "flame.fill"
        case .rest: return "bed.double.fill"
        case .hrv: return "waveform.path.ecg"
        case .heartRate: return "heart.fill"
        case .water: return "drop.fill"
        case .nextSession: return "figure.strengthtraining.traditional"
        case .stress: return "waveform.path"
        case .goal: return "target"
        }
    }

    var color: Color {
        switch self {
        case .charge: return ForgeWatchPalette.charge
        case .effort: return ForgeWatchPalette.effort
        case .rest: return ForgeWatchPalette.rest
        case .hrv: return ForgeWatchPalette.charge
        case .heartRate: return ForgeWatchPalette.heart
        case .water: return ForgeWatchPalette.hydration
        case .nextSession: return ForgeWatchPalette.training
        case .stress: return ForgeWatchPalette.stress
        case .goal: return ForgeWatchPalette.positive
        }
    }

    /// The page a tap on this metric opens in the watch app.
    var link: WatchDeepLink {
        switch self {
        case .charge, .hrv: return .today(detail: "charge")
        case .effort: return .today(detail: "effort")
        case .rest: return .today(detail: "rest")
        case .heartRate: return .today(detail: "heartRate")
        case .water: return .today(detail: "water")
        case .stress: return .today(detail: "stress")
        case .goal: return .today(detail: "goals")
        case .nextSession: return .workouts
        }
    }
}

// MARK: - The view

struct NOOPMetricView: View {
    @Environment(\.widgetFamily) private var family
    let metric: ComplicationMetric
    let entry: NOOPEntry

    private var data: ComplicationData { entry.data }
    private var date: Date { entry.date }

    var body: some View {
        Group {
            switch metric {
            case .charge: NOOPChargeView(entry: entry)
            case .goal: NOOPGoalComplicationView(entry: entry)
            default: metricBody
            }
        }
        .widgetURL(metric.link.url)
    }

    @ViewBuilder private var metricBody: some View {
        switch family {
        case .accessoryInline: Text(inlineText)
        case .accessoryRectangular: rectangular
        #if os(watchOS)
        case .accessoryCorner: corner
        #endif
        default: circular
        }
    }

    // MARK: The value, one resolver per metric

    /// The short figure (a dash without data).
    private var valueText: String {
        switch metric {
        case .effort: return data.effortText(at: date) ?? "–"
        case .rest: return data.readout(.rest, at: date).numberText
        case .hrv: return data.hrv(at: date).value.map { ComplicationFormat.whole($0) } ?? "–"
        case .water: return ComplicationFormat.litres(data.waterMl(at: date))
        case .stress: return data.stressNow(at: date).map { ComplicationFormat.stress($0) } ?? "–"
        case .heartRate: return data.heartRate(at: date).map { ComplicationFormat.whole($0.bpm) } ?? "–"
        case .nextSession: return data.nextSession(at: date)?.at.map { ComplicationFormat.time($0) } ?? "–"
        case .charge, .goal: return "–"
        }
    }

    /// The gauge fill (0...1), nil for metrics without a scale.
    private var fraction: Double? {
        switch metric {
        case .effort, .rest:
            let r = data.readout(metric, at: date)
            return r.isValue ? r.fraction : 0
        case .water:
            guard let goal = data.waterGoalMl else { return nil }
            return min(1, data.waterMl(at: date) / goal)
        case .stress:
            return data.stressNow(at: date).map { min(1, max(0, $0 / StressTrace.domainMax)) } ?? 0
        default:
            return nil
        }
    }

    private var isCalibrating: Bool {
        switch metric {
        case .effort, .rest:
            if case .calibrating = data.readout(metric, at: date) { return true }
            return false
        default:
            return false
        }
    }

    private var hasValue: Bool { valueText != "–" }

    // MARK: Circular

    @ViewBuilder private var circular: some View {
        if let fraction {
            // Water fills toward a goal (a capacity ring); a score sits on its 0 to 100 scale.
            if metric == .water {
                gauge(fraction)
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(metric.color)
                    .widgetAccentable()
                    .accessibilityLabel(accessibilityText)
            } else {
                gauge(fraction)
                    .gaugeStyle(.accessoryCircular)
                    .tint(metric.color)
                    .widgetAccentable()
                    .accessibilityLabel(accessibilityText)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: metric == .nextSession ? (data.nextSession(at: date)?.symbol ?? metric.symbol)
                                                             : metric.symbol)
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(metric.color)
                        .widgetAccentable()
                    Text(valueText)
                        .font(ForgeWatchPalette.Font.label)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
        }
    }

    private func gauge(_ fraction: Double) -> some View {
        Gauge(value: fraction) {
            Image(systemName: metric.symbol)
        } currentValueLabel: {
            Text(valueText)
                .font(ForgeWatchPalette.Font.value)
                .minimumScaleFactor(0.5)
        }
    }

    // MARK: Corner

    #if os(watchOS)
    private var corner: some View {
        Text(valueText)
            .font(ForgeWatchPalette.Font.value)
            .foregroundStyle(hasValue ? metric.color : ForgeWatchPalette.tertiaryText)
            .widgetAccentable()
            .widgetLabel {
                if let fraction, metric == .water {
                    Gauge(value: fraction) { Text(metric.title) }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(metric.color)
                } else {
                    Text(isCalibrating ? String(localized: "\(metric.title) · cal") : metric.title)
                }
            }
            .accessibilityLabel(accessibilityText)
    }
    #endif

    // MARK: Inline

    private var inlineText: String {
        if data.snapshot == nil && data.bundle == nil { return String(localized: "NOOP · open on iPhone") }
        switch metric {
        case .water:
            return String(localized: "Water \(ComplicationFormat.whole(data.waterMl(at: date))) ml")
        case .hrv:
            return String(localized: "HRV \(valueText) ms")
        case .heartRate:
            guard let hr = data.heartRate(at: date) else { return String(localized: "Heart rate –") }
            return String(localized: "\(ComplicationFormat.whole(hr.bpm)) bpm at \(ComplicationFormat.time(hr.at))")
        case .nextSession:
            guard let s = data.nextSession(at: date) else { return String(localized: "Nothing planned") }
            if let at = s.at { return "\(s.title) · \(ComplicationFormat.time(at))" }
            return s.title
        default:
            if isCalibrating { return String(localized: "\(metric.title) calibrating") }
            return "\(metric.title) \(valueText)"
        }
    }

    // MARK: Rectangular

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(metric.title, systemImage: metric.symbol)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(metric.color)
                .widgetAccentable()
                .lineLimit(1)
            switch metric {
            case .nextSession: sessionCard
            case .stress: stressCard
            case .water: waterCard
            case .hrv: hrvCard
            case .heartRate: heartCard
            default: scoreCard
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valueText)
                    .font(ForgeWatchPalette.Font.large)
                    .foregroundStyle(hasValue ? ForgeWatchPalette.primaryText : ForgeWatchPalette.tertiaryText)
                if isCalibrating {
                    Text("cal")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.tertiaryText)
                }
            }
            if metric == .rest, let line = data.sleepSummary(at: date) {
                Text(line)
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .lineLimit(1)
            } else if let snap = data.snapshot {
                Text(snap.freshnessText(now: date))
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
    }

    private var hrvCard: some View {
        let hrv = data.hrv(at: date)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(valueText)
                    .font(ForgeWatchPalette.Font.large)
                    .foregroundStyle(hasValue ? ForgeWatchPalette.primaryText : ForgeWatchPalette.tertiaryText)
                Text("ms")
                    .font(ForgeWatchPalette.Font.unit)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
            if let usual = hrv.usual {
                Text("Usual \(ComplicationFormat.whole(usual.low))–\(ComplicationFormat.whole(usual.high))")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
    }

    @ViewBuilder private var heartCard: some View {
        if let hr = data.heartRate(at: date) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(ComplicationFormat.whole(hr.bpm))
                            .font(ForgeWatchPalette.Font.large)
                            .foregroundStyle(ForgeWatchPalette.primaryText)
                        Text("bpm")
                            .font(ForgeWatchPalette.Font.unit)
                            .foregroundStyle(ForgeWatchPalette.secondaryText)
                    }
                    Text(ComplicationFormat.time(hr.at))
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.tertiaryText)
                }
                .fixedSize()
                if let trace = hr.trace {
                    ComplicationSparkline(values: trace.values, upper: max(120, (trace.values.compactMap { $0 }.max() ?? 0) + 10))
                        .stroke(ForgeWatchPalette.heart, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .widgetAccentable()
                        .frame(height: 24)
                }
            }
        } else {
            Text("No heart rate from your strap today")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
        }
    }

    private var waterCard: some View {
        let ml = data.waterMl(at: date)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(ComplicationFormat.whole(ml))
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                Text("ml")
                    .font(ForgeWatchPalette.Font.unit)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
            if let goal = data.waterGoalMl {
                Gauge(value: min(1, ml / goal)) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(ForgeWatchPalette.hydration)
                Text("of \(ComplicationFormat.whole(goal)) ml")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
        }
    }

    @ViewBuilder private var sessionCard: some View {
        if let s = data.nextSession(at: date) {
            Text(s.title)
                .font(ForgeWatchPalette.Font.value)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .lineLimit(1)
            if let at = s.at {
                HStack(spacing: 4) {
                    Text(ComplicationFormat.time(at))
                    if at > date {
                        Text(at, style: .relative)
                    }
                }
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .lineLimit(1)
            }
        } else {
            Text("Nothing planned")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
        }
    }

    @ViewBuilder private var stressCard: some View {
        if let trace = data.stressTrace(at: date), let now = trace.lastValue {
            HStack(alignment: .center, spacing: 6) {
                Text(ComplicationFormat.stress(now))
                    .font(ForgeWatchPalette.Font.large)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                ComplicationSparkline(values: trace.values, upper: StressTrace.domainMax)
                    .stroke(ForgeWatchPalette.stress, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .widgetAccentable()
                    .frame(height: 24)
            }
        } else {
            Text("No stress scored today yet")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
        }
    }

    // MARK: Accessibility

    private var accessibilityText: String {
        if metric == .water || metric == .nextSession { return inlineText }
        if isCalibrating { return String(localized: "\(metric.title) calibrating") }
        return hasValue ? "\(metric.title) \(valueText)" : String(localized: "\(metric.title) unavailable")
    }
}

/// A day trace as a line in its box on a fixed 0...upper scale; a gap breaks the line.
struct ComplicationSparkline: Shape {
    let values: [Double?]
    let upper: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, upper > 0 else { return path }
        let stepX = rect.width / CGFloat(values.count - 1)
        var drawing = false
        for (i, v) in values.enumerated() {
            guard let v else {
                drawing = false
                continue
            }
            let f = CGFloat(min(max(v / upper, 0), 1))
            let p = CGPoint(x: rect.minX + CGFloat(i) * stepX, y: rect.maxY - f * rect.height)
            if drawing { path.addLine(to: p) } else { path.move(to: p) }
            drawing = true
        }
        return path
    }
}

// MARK: - Fixed complications

/// One fixed complication per metric, each a StaticConfiguration on the shared provider.
struct NOOPRestComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPRestComplication", metric: .rest,
                                     name: "NOOP Rest", description: "Your Rest score and last night's sleep.")
    }
}

struct NOOPEffortComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPEffortComplication", metric: .effort,
                                     name: "NOOP Effort", description: "Today's Effort as the phone shows it.")
    }
}

struct NOOPHRVComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPHRVComplication", metric: .hrv,
                                     name: "NOOP HRV", description: "Today's HRV and your usual range.")
    }
}

struct NOOPWaterComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPWaterComplication", metric: .water,
                                     name: "NOOP Water", description: "Water today against your goal.")
    }
}

struct NOOPNextSessionComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPNextSessionComplication", metric: .nextSession,
                                     name: "NOOP Next session", description: "Your next planned session.")
    }
}

struct NOOPHeartRateComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPHeartRateComplication", metric: .heartRate,
                                     name: "NOOP Heart rate",
                                     description: "Your strap's last heart rate and today's curve. A tap shows it live.")
    }
}

struct NOOPStressComplication: Widget {
    var body: some WidgetConfiguration {
        NOOPMetricConfiguration.make(kind: "NOOPStressComplication", metric: .stress,
                                     name: "NOOP Stress", description: "Your stress level now and through the day.")
    }
}

enum NOOPMetricConfiguration {
    static func make(kind: String, metric: ComplicationMetric, name: LocalizedStringKey,
                     description: LocalizedStringKey) -> some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            NOOPMetricView(metric: metric, entry: entry)
                .containerBackground(ForgeWatchPalette.canvas, for: .widget)
        }
        .configurationDisplayName(name)
        .description(description)
        .supportedFamilies(NOOPFamilies.all)
    }
}

// MARK: - The configurable complication (the wearer picks the metric)

struct SelectMetricIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a metric"
    static let description = IntentDescription("Pick what this complication shows.")

    @Parameter(title: "Metric", default: .charge)
    var metric: ComplicationMetric

    init() {}

    init(metric: ComplicationMetric) {
        self.metric = metric
    }
}

struct NOOPMetricIntentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), data: .preview)
    }

    func snapshot(for configuration: SelectMetricIntent, in context: Context) async -> NOOPEntry {
        NOOPEntry(date: Date(), data: context.isPreview ? .preview : .load(), focus: configuration.metric)
    }

    func timeline(for configuration: SelectMetricIntent, in context: Context) async -> Timeline<NOOPEntry> {
        NOOPTimeline.standard(data: .load(), focus: configuration.metric)
    }

    #if os(watchOS)
    /// watchOS has no editing sheet for a complication's intent: each metric is offered as its own
    /// ready-made complication in the face editor.
    func recommendations() -> [AppIntentRecommendation<SelectMetricIntent>] {
        ComplicationMetric.allCases.map { metric in
            AppIntentRecommendation(intent: SelectMetricIntent(metric: metric), description: metric.resource)
        }
    }
    #endif
}

struct NOOPMetricComplication: Widget {
    let kind = "NOOPMetricComplication"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectMetricIntent.self, provider: NOOPMetricIntentProvider()) { entry in
            NOOPMetricView(metric: entry.focus, entry: entry)
                .containerBackground(ForgeWatchPalette.canvas, for: .widget)
        }
        .configurationDisplayName("NOOP Metric")
        .description("The NOOP value you choose.")
        .supportedFamilies(NOOPFamilies.all)
    }
}
