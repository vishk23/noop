import WidgetKit
import SwiftUI
import StrandDesign

// MARK: - The Smart Stack card
//
// One rectangular card that shows what matters at the moment, with a relevance the system uses to raise
// it in the Smart Stack (watchOS 10): Charge with Effort and Rest in the morning, the next session in the
// ninety minutes before it starts, Rest and last night's sleep in the evening, and water through the day
// while it is short of the goal. The card draws through the same metric views as the complications.

enum SmartStackPlan {
    /// How long before a planned session the card turns to it.
    static let sessionLead: TimeInterval = 90 * 60
    /// The local hours at which the card's focus may change.
    static let boundaryHours = [0, 5, 11, 20]

    /// What the card shows at `date`, and how relevant that is (0 to 1).
    static func focus(at date: Date, data: ComplicationData) -> (metric: ComplicationMetric, score: Float) {
        if let at = data.nextSession(at: date)?.at, at > date, at.timeIntervalSince(date) <= sessionLead {
            return (.nextSession, 0.9)
        }
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<11:
            return (.charge, data.readout(.charge, at: date).isValue ? 0.8 : 0.2)
        case 20..<24:
            return (.rest, data.readout(.rest, at: date).isValue ? 0.6 : 0.2)
        case 11..<20:
            if let goal = data.waterGoalMl, data.waterMl(at: date) < goal { return (.water, 0.3) }
            return (.charge, 0.1)
        default:
            return (.charge, 0.05)
        }
    }

    /// Entries at each moment the focus may change over the next day, each with its relevance for the
    /// stretch until the next entry. The app reloads the timeline whenever the phone's state changes.
    static func timeline(data: ComplicationData, now: Date = Date()) -> Timeline<NOOPEntry> {
        let cal = Calendar.current
        let horizon = now.addingTimeInterval(24 * 3600)
        var points: Set<Date> = [now]
        for offset in 0...1 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            for hour in boundaryHours {
                if let d = cal.date(byAdding: .hour, value: hour, to: day) { points.insert(d) }
            }
        }
        if let at = data.nextSession(at: now)?.at {
            points.insert(at.addingTimeInterval(-sessionLead))
            points.insert(at)
        }
        let dates = points.filter { $0 >= now && $0 <= horizon }.sorted()
        var entries: [NOOPEntry] = []
        for (i, d) in dates.enumerated() {
            let end = i + 1 < dates.count ? dates[i + 1] : horizon
            let pick = Self.focus(at: d, data: data)
            entries.append(NOOPEntry(date: d, data: data,
                                     relevance: TimelineEntryRelevance(score: pick.score,
                                                                       duration: max(60, end.timeIntervalSince(d))),
                                     focus: pick.metric))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct NOOPSmartStackProvider: TimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), data: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (NOOPEntry) -> Void) {
        let data: ComplicationData = context.isPreview ? .preview : .load()
        let now = Date()
        completion(NOOPEntry(date: now, data: data, focus: SmartStackPlan.focus(at: now, data: data).metric))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NOOPEntry>) -> Void) {
        completion(SmartStackPlan.timeline(data: .load()))
    }
}

struct NOOPSmartStackWidget: Widget {
    let kind = "NOOPSmartStackWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPSmartStackProvider()) { entry in
            NOOPMetricView(metric: entry.focus, entry: entry)
                .containerBackground(ForgeWatchPalette.tile, for: .widget)
        }
        .configurationDisplayName("NOOP Today")
        .description("Charge in the morning, your next session before it starts, Rest in the evening.")
        .supportedFamilies([.accessoryRectangular])
    }
}
