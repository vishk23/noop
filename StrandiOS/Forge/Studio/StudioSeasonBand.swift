#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining

// The season band (ui-brief.md, focal moment 1): weeks left to right, each a column of its planned minutes stacked
// by kind colour, the phases as soft bands under the columns, the event as a flag on its week and today as a marker.
// It scrolls by week and a tap selects the week the board below shows.
//
// Analysis migration required: no.

struct StudioSeasonBand: View {
    let weeks: [StudioSeasonWeek]
    /// The week holding today, if the plan has started.
    let currentWeek: Int?
    /// The week of the leading goal's event, if it has one.
    let eventWeek: Int?
    @Binding var selected: Int
    /// The compact band of the Training tab: shorter columns, no phase labels.
    var compact = false

    @ScaledMetric(relativeTo: .caption) private var minimumSlot: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The band's own width, so a short season fills it instead of hugging the left edge.
    @State private var available: CGFloat = 0
    /// The phase strip's height above the curve, so the scale's words sit on their lines at every text size.
    @State private var stripHeight: CGFloat = 0

    private var maxMinutes: Int { max(weeks.map(\.total).max() ?? 0, 60) }
    private var curveHeight: CGFloat { compact ? 40 : 120 }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    if !compact {
                        phaseStrip.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripHeight = $0 }
                    }
                    HStack(spacing: 0) {
                        ForEach(weeks) { week in column(week).id(week.id) }
                    }
                    .background(alignment: .top) {
                        StudioSeasonCurve(weeks: weeks, selected: selected, eventWeek: eventWeek, slot: slot,
                                          maxMinutes: maxMinutes, labelled: !compact)
                            .frame(width: CGFloat(weeks.count) * slot, height: curveHeight)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            // The scale's words at the band's visible right edge, outside the scrolling season, so a long season at a
            // large text size still shows what its lines mean.
            .overlay(alignment: .topTrailing) {
                if !compact {
                    ZStack(alignment: .topTrailing) {
                        ForEach([maxMinutes, maxMinutes / 2], id: \.self) { level in
                            StudioSeasonCurve.scaleLabel(level)
                                .offset(y: stripHeight + 8 + StudioSeasonCurve.levelY(level, of: maxMinutes,
                                                                                         height: curveHeight) + 4)
                        }
                    }
                    .padding(.trailing, 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onAppear { reader.scrollTo(currentWeek ?? selected, anchor: .center) }
            .onChange(of: selected) { _, week in
                withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo(week, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .contain)
    }

    private func column(_ week: StudioSeasonWeek) -> some View {
        let isSelected = week.id == selected
        return Button {
            selected = week.id
        } label: {
            VStack(spacing: 4) {
                Color.clear.frame(height: curveHeight)
                Text(weekLabel(week))
                    .font(.system(.caption2, design: .rounded, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? ForgeColor.text : ForgeColor.tertiary)
                    .monospacedDigit()
                Circle()
                    .fill(week.id == currentWeek ? ForgeColor.text : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(width: slot)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText(week))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The phases as names over thin lines under their weeks; the phase of the selected week is drawn darker.
    private var phaseStrip: some View {
        // Each run sits over its own weeks: placed by its first week, so a week without a phase leaves a gap
        // instead of shifting every later band.
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: CGFloat(weeks.count) * slot, height: 22)
            ForEach(phaseRuns, id: \.start) { run in
                let width = CGFloat(run.count) * slot - 6
                let current = (run.start..<(run.start + run.count)).contains(selected)
                VStack(alignment: .leading, spacing: 4) {
                    Text(width >= 48 ? StudioPhaseText.name(run.kind) : " ")
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundStyle(current ? ForgeColor.text : ForgeColor.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Capsule()
                        .fill(current ? ForgeColor.text : ForgeColor.separator)
                        .frame(height: 3)
                }
                .frame(width: width, alignment: .leading)
                .offset(x: CGFloat(index(of: run.start)) * slot + 3)
            }
        }
        // Chart labels, read in full elsewhere: past this size a short phase was cut to its first letters.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    /// One week's width in the band: the band's width shared out, never narrower than a readable week number.
    private var slot: CGFloat {
        guard !weeks.isEmpty, available > 0 else { return minimumSlot }
        return max(minimumSlot, available / CGFloat(weeks.count))
    }

    private func index(of weekId: Int) -> Int { weeks.firstIndex { $0.id == weekId } ?? 0 }

    private var phaseRuns: [(kind: StudioPhase.Kind, start: Int, count: Int)] {
        var runs: [(kind: StudioPhase.Kind, start: Int, count: Int)] = []
        for week in weeks {
            guard let kind = week.phase else { continue }
            if let last = runs.last, last.kind == kind, last.start + last.count == week.id {
                runs[runs.count - 1].count += 1
            } else {
                runs.append((kind, week.id, 1))
            }
        }
        return runs
    }

    private func weekLabel(_ week: StudioSeasonWeek) -> String { "\(week.id + 1)" }

    private func accessibilityText(_ week: StudioSeasonWeek) -> String {
        var parts = [String(localized: "Week \(week.id + 1)")]
        if let phase = week.phase { parts.append(StudioPhaseText.name(phase)) }
        parts.append(String(localized: "\(week.total) min planned"))
        if week.lighter { parts.append(String(localized: "Lighter week")) }
        if week.id == eventWeek { parts.append(String(localized: "Event")) }
        if week.id == currentWeek { parts.append(String(localized: "This week")) }
        return parts.joined(separator: ", ")
    }
}
#endif
