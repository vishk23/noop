import WidgetKit
import SwiftUI
import StrandDesign

// MARK: - NOOP Charge and Goal complications
//
// Charge (recovery) on the wrist, the headline complication. The iPhone is the brain; this ONLY displays
// the phone's latest scores (`ComplicationData`, the same App Group state the watch app shows). It never
// recomputes a score.
//
// The honesty rule carries through: a CALIBRATING score has a nil number plus its Calibrating flag set,
// and renders as a dash with a subtle "cal" marker, never a fabricated number. With no data at all the
// face shows a NEUTRAL placeholder (a dash + a sync hint), not a zero, so an empty face never reads as
// "your Charge is 0".
//
// Families: accessoryCircular (ring + number), accessoryCorner, accessoryInline (text), and
// accessoryRectangular (a compact card with all three scores).

// MARK: - The complication view

struct NOOPChargeView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    // MARK: One shared staleness decision
    //
    // Every family routes through `ComplicationData.readout`, which collapses each score of an aged-out
    // snapshot to the same calibrating dash, so a days-old snapshot never reads as live in ANY family.

    /// True when we have a snapshot but it is too old to present as current. nil snapshot is handled
    /// separately as the neutral placeholder, so this is purely about an aged-out real snapshot.
    private var isStale: Bool { entry.data.isStale(at: entry.date) }

    private var charge: ScoreReadout { entry.data.readout(.charge, at: entry.date) }
    private var effort: ScoreReadout { entry.data.readout(.effort, at: entry.date) }
    private var rest: ScoreReadout { entry.data.readout(.rest, at: entry.date) }

    /// True when nothing has ever synced from the phone. Drives the neutral placeholder.
    private var noSnapshot: Bool { entry.snapshot == nil }

    /// The honest recency label for the families that have room for one, straight from the contract.
    private var freshness: String? {
        guard let snap = entry.snapshot else { return nil }
        return snap.freshnessText(now: entry.date)
    }

    /// True when the snapshot's scores read as current ("Today" / "just now"). The families below skip
    /// the recency label in that case because it adds no information next to a live-looking number.
    /// Decided by the SEMANTIC flag on the shared contract, never by comparing the localized display
    /// text `freshness` returns; a display-text comparison would silently stop matching in every
    /// language the string catalogs translate.
    private var isFreshToday: Bool {
        entry.snapshot?.isFreshToday(now: entry.date) ?? false
    }

    var body: some View {
        switch family {
        case .accessoryInline:      Text(inlineText)
        case .accessoryRectangular: rectangular
        #if os(watchOS)
        case .accessoryCorner:      corner
        #endif
        default:                    circular
        }
    }

    // MARK: Charge tint
    //
    // Tinted to the Charge colour world only when we have a real number. A calibrating or missing
    // Charge stays neutral so the empty ring never borrows a "good"/"bad" colour it did not earn.

    private var chargeTint: Color {
        if case let .value(v) = charge { return ForgeWatchPalette.charge(Double(v)) }
        return ForgeWatchPalette.tertiaryText
    }

    // MARK: accessoryCircular — a ring + the Charge number
    //
    // The clean NOOP ring, scaled to the watch face. WidgetKit tints accessory complications with the
    // face's vibrant colour by default; we use a Gauge so the system renders a crisp circular ring,
    // and tint it to the Charge colour where we have a real value. A small "cal" marker replaces the
    // number when Charge is calibrating.

    private var circular: some View {
        Gauge(value: charge.fraction, in: 0...1) {
            // The minimumValueLabel slot stays empty; the centre carries the read-out.
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: 0) {
                Text(charge.numberText)
                    .font(ForgeWatchPalette.Font.value)
                    .minimumScaleFactor(0.6)
                if case .calibrating = charge {
                    calPip
                }
            }
        }
        .gaugeStyle(.accessoryCircular)
        .tint(chargeTint)
        // The curved label carries the recency so even the tiny circle is honest: "Charge · 2h ago"
        // when aging, plain "Charge" when fresh, a sync hint when nothing has synced.
        .widgetLabel(circularLabel)
        .widgetAccentable()
        .accessibilityLabel(accessibilityCharge)
    }

    /// The circular family's curved widgetLabel. Appends the freshness once a snapshot starts aging so
    /// the number above it is never read as live; stays "Charge" while it is fresh.
    private var circularLabel: String {
        guard let fresh = freshness else { return String(localized: "Charge") }
        if isStale { return String(localized: "Charge · \(fresh)") }
        // A current snapshot's label adds no information next to a live-looking ring, so keep it clean.
        if isFreshToday { return String(localized: "Charge") }
        return String(localized: "Charge · \(fresh)")
    }

    // MARK: accessoryCorner — number hugging the corner, "Charge" curved along the bezel

    private var corner: some View {
        Text(charge.numberText)
            .font(ForgeWatchPalette.Font.value)
            .foregroundStyle(chargeTint)
            .widgetAccentable()
            // The curved label rides the watch-face bezel. When calibrating we say so plainly rather
            // than leaving a bare dash with no context.
            .widgetLabel {
                Text(cornerLabel)
            }
            .accessibilityLabel(accessibilityCharge)
    }

    private var cornerLabel: String {
        switch charge {
        case .value:
            // Real number: ride the bezel with the recency so an aging score stays honest. A current
            // snapshot keeps the plain label (semantic flag, not a display-text comparison).
            guard let fresh = freshness, !isFreshToday else { return String(localized: "Charge") }
            return String(localized: "Charge · \(fresh)")
        case .calibrating:
            // When the dash is here because the whole snapshot went stale, say so plainly rather than
            // "cal" (which means "needs more data", a different thing).
            if isStale {
                let fresh = freshness ?? String(localized: "stale")
                return String(localized: "Charge · \(fresh)")
            }
            return String(localized: "Charge · cal")
        case .missing:
            return noSnapshot ? String(localized: "Open NOOP") : String(localized: "Charge")
        }
    }

    // MARK: accessoryInline — a single line of text along the top of the face

    private var inlineText: String {
        if noSnapshot { return String(localized: "NOOP · open on iPhone") }
        // When the snapshot has aged out we never print the old number; we say it is stale and how old.
        if isStale {
            let fresh = freshness ?? String(localized: "old")
            return String(localized: "Charge stale · \(fresh)")
        }
        switch charge {
        case .value(let v):
            // A fresh number reads as live, so append the recency once it starts to age.
            let suffix = inlineFreshnessSuffix
            if let hr = entry.snapshot?.hr { return String(localized: "Charge \(v) · \(hr) bpm\(suffix)") }
            return String(localized: "Charge \(v)\(suffix)")
        case .calibrating:
            return String(localized: "Charge calibrating")
        case .missing:
            return String(localized: "Charge –")
        }
    }

    /// " · 2h ago" appended to the inline line once a snapshot ages, empty while it is fresh so a live
    /// reading stays uncluttered. Keyed off the semantic flag, never the localized display text.
    private var inlineFreshnessSuffix: String {
        guard let fresh = freshness, !isFreshToday else { return "" }
        return " · \(fresh)"
    }

    // MARK: accessoryRectangular — a compact card showing all three scores
    //
    // The richest family: a small NOOP header line plus the Charge / Effort / Rest triplet, each a
    // number (or a dash + cal marker) over its label. This is the only place all three scores live, so
    // it doubles as the "everything at a glance" face.

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Header: the wordmark + the snapshot age (or a sync hint when empty).
            HStack(spacing: 4) {
                Text("NOOP")
                    .font(ForgeWatchPalette.Font.label)
                    .tracking(0.5)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                Spacer(minLength: 0)
                Text(headerTrailing)
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
            }
            // The three scores, equal-width.
            HStack(alignment: .top, spacing: 0) {
                scoreCell(String(localized: "Charge"), readout: charge, tint: chargeTint)
                scoreCell(String(localized: "Effort"), readout: effort, tint: effortTint,
                          shown: entry.snapshot?.effortShown)
                scoreCell(String(localized: "Rest"), readout: rest, tint: restTint)
            }
        }
        .widgetAccentable()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRectangular)
    }

    /// The trailing header text: a sync hint when empty, otherwise the honest recency label so a stale
    /// snapshot reads as "Yesterday" / "2h ago" rather than implying it is live. The three cells below
    /// already collapse to the calibrating dash when stale, so the header and the numbers agree.
    private var headerTrailing: String {
        guard let snap = entry.snapshot else { return String(localized: "open iPhone") }
        return snap.freshnessText(now: entry.date)
    }

    /// One labelled score in the rectangular card. A real value tints to its colour world; a
    /// calibrating score shows a dash plus a tiny "cal" marker; missing shows a neutral dash.
    private func scoreCell(_ label: String, readout: ScoreReadout, tint: Color,
                           shown: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(readout.isValue ? (shown ?? readout.numberText) : readout.numberText)
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(readout.isValue ? tint : ForgeWatchPalette.tertiaryText)
                    .minimumScaleFactor(0.7)
                if case .calibrating = readout {
                    Text("cal")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.tertiaryText)
                        .padding(.horizontal, 2)
                        .background(
                            Capsule().fill(ForgeWatchPalette.tileRaised)
                        )
                }
            }
            Text(label)
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Effort / Rest tints (rectangular only)

    private var effortTint: Color {
        if effort.isValue { return ForgeWatchPalette.effort }
        return ForgeWatchPalette.tertiaryText
    }
    private var restTint: Color {
        if rest.isValue { return ForgeWatchPalette.rest }
        return ForgeWatchPalette.tertiaryText
    }

    // MARK: The "cal" marker
    //
    // A subtle, lowercase "cal" pill. Small and tertiary so it reads as a status footnote, not an
    // alarm. This is what the honesty rule looks like on a tiny face: a dash plus this, never a number.

    private var calPip: some View {
        Text("cal")
            .font(ForgeWatchPalette.Font.caption)
            .minimumScaleFactor(0.5)
            .foregroundStyle(ForgeWatchPalette.tertiaryText)
    }

    // MARK: Accessibility

    private var accessibilityCharge: String {
        // A stale snapshot collapses to the calibrating dash visually, but for VoiceOver we say WHY it
        // is a dash plainly so it is never mistaken for "still calibrating".
        if isStale {
            let fresh = freshness ?? String(localized: "a while ago")
            return String(localized: "Charge out of date, last synced \(fresh). Open NOOP on iPhone.")
        }
        switch charge {
        case .value(let v):    return String(localized: "Charge \(v) out of 100")
        case .calibrating:     return String(localized: "Charge calibrating, needs more data")
        case .missing:         return noSnapshot ? String(localized: "No data, open NOOP on iPhone")
                                                 : String(localized: "Charge unavailable")
        }
    }

    private var accessibilityRectangular: String {
        if noSnapshot { return String(localized: "NOOP. No data yet, open NOOP on your iPhone to sync.") }
        if isStale {
            let fresh = freshness ?? String(localized: "a while ago")
            return String(localized: "NOOP. Scores out of date, last synced \(fresh). Open NOOP on iPhone to refresh.")
        }
        func phrase(_ label: String, _ r: ScoreReadout) -> String {
            switch r {
            case .value(let v):  return String(localized: "\(label) \(v)")
            case .calibrating:   return String(localized: "\(label) calibrating")
            case .missing:       return String(localized: "\(label) unavailable")
            }
        }
        let chargePhrase = phrase(String(localized: "Charge"), charge)
        let effortPhrase: String
        if case .value = effort, let shown = entry.snapshot?.effortShown {
            effortPhrase = String(localized: "Effort \(shown) out of 21")
        } else {
            effortPhrase = phrase(String(localized: "Effort"), effort)
        }
        let restPhrase = phrase(String(localized: "Rest"), rest)
        return String(localized: "NOOP. \(chargePhrase), \(effortPhrase), \(restPhrase).")
    }

    // Snapshot recency now comes straight from the shared contract (`freshnessText` / `isStale` on
    // WatchScoreSnapshot) so the watch app glance and this complication phrase age identically. The
    // old local ageString helper was retired with that move.
}

// MARK: - Widget declaration

/// The accessory families a complication offers. `accessoryCorner` exists only on watchOS; Xcode also
/// type-checks the embedded watch extension in the iPhone compiler slice, where it is unavailable.
enum NOOPFamilies {
    static var all: [WidgetFamily] {
        #if os(watchOS)
        [.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular]
        #else
        [.accessoryCircular, .accessoryInline, .accessoryRectangular]
        #endif
    }
}

struct NOOPChargeComplication: Widget {
    let kind = "NOOPChargeComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            NOOPChargeView(entry: entry)
                .containerBackground(ForgeWatchPalette.canvas, for: .widget)
                .widgetURL(ComplicationMetric.charge.link.url)
        }
        .configurationDisplayName("NOOP Charge")
        .description("Your Charge (recovery) on the watch face, with Effort and Rest in the rectangular card.")
        .supportedFamilies(NOOPFamilies.all)
    }
}

// MARK: - Goal complication

/// The most important goal on the watch face: a capacity ring with "2/4", or the line "Runs: 2 to go".
/// Worded and ordered by the phone (its goal list when the bundle carries one, else the snapshot's);
/// nothing is computed here.
struct NOOPGoalComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    var body: some View {
        Group {
            if let goal = entry.data.goal {
                switch family {
                case .accessoryInline:
                    Text("\(goal.name): \(goal.headline)")
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(entry.data.goalList.prefix(2).enumerated()), id: \.offset) { _, g in
                            HStack {
                                Text(g.name)
                                    .font(ForgeWatchPalette.Font.caption.weight(.semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(g.progress)
                                    .font(ForgeWatchPalette.Font.caption)
                                    .monospacedDigit()
                            }
                            Gauge(value: min(1, max(0, g.fraction))) { EmptyView() }
                                .gaugeStyle(.accessoryLinearCapacity)
                                .tint(ForgeWatchPalette.positive)
                        }
                    }
                default:
                    Gauge(value: min(1, max(0, goal.fraction))) {
                        Image(systemName: goal.symbol)
                    } currentValueLabel: {
                        Text(goal.progress)
                            .font(ForgeWatchPalette.Font.caption.weight(.semibold))
                            .minimumScaleFactor(0.6)
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(ForgeWatchPalette.positive)
                }
            } else {
                Image(systemName: "target")
            }
        }
        .widgetAccentable()
    }
}

struct NOOPGoalComplication: Widget {
    let kind = "NOOPGoalComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NOOPProvider()) { entry in
            NOOPGoalComplicationView(entry: entry)
                .containerBackground(ForgeWatchPalette.canvas, for: .widget)
                .widgetURL(ComplicationMetric.goal.link.url)
        }
        .configurationDisplayName("NOOP Goal")
        .description("Your most important weekly goal on the watch face.")
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}
