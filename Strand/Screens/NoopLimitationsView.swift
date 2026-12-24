import SwiftUI
import StrandDesign

// MARK: - NoopLimitationsView — "what NOOP can (and can't) read off each strap"
//
// The iOS/macOS twin of Android's NoopLimitationsScreen: a plain tri-state capability grid listing every
// metric NOOP surfaces and whether it comes off a WHOOP 4.0, 5.0 or MG. Marks mirror the
// decoder/analytics truth (Interpreter / AnalyticsEngine / HistoricalStreams): full = read and shown;
// partial = an on-device estimate; none = not off that strap
// (SpO₂ % on a 4.0 comes only from an import; blood pressure has no path). A legend carries the meaning
// in place of per-row prose.
// Rendered through the shared ScreenScaffold like every other destination — reached from the iOS More tab
// (Data group) and the macOS sidebar (Data & App); navigation chrome (back / tab bar) handles dismissal.

struct NoopLimitationsView: View {

    /// Tri-state support for a metric on a given strap — honest, never overstated.
    private enum LimitState {
        case full, partial, none

        /// SF Symbol glyph shown in the strap column.
        var glyph: String {
            switch self {
            case .full:    return "checkmark"
            case .partial: return "minus"
            case .none:    return "xmark"
            }
        }

        var tint: Color {
            switch self {
            case .full:    return StrandPalette.statusPositive
            case .partial: return StrandPalette.statusWarning
            case .none:    return StrandPalette.textTertiary
            }
        }

        /// Spoken label for the row's accessibility description.
        var spoken: String {
            switch self {
            case .full:    return String(localized: "yes")
            case .partial: return String(localized: "partly")
            case .none:    return String(localized: "no")
            }
        }
    }

    /// One row: a metric, and how NOOP shows it for each strap model. No note: the legend carries the meaning.
    /// 5.0 and MG have separate columns because the MG's ECG is the one difference between them a wearer asks about.
    private struct LimitRow: Identifiable {
        let feature: LocalizedStringKey
        let spokenFeature: String
        let whoop4: LimitState
        let whoop5: LimitState
        let mg: LimitState
        var id: String { spokenFeature }

        init(feature: LocalizedStringKey, spokenFeature: String, whoop4: LimitState, whoop5: LimitState,
             mg: LimitState? = nil) {
            self.feature = feature
            self.spokenFeature = spokenFeature
            self.whoop4 = whoop4
            self.whoop5 = whoop5
            self.mg = mg ?? whoop5
        }
    }

    /// The table answers "does NOOP show this for my strap", not "does the strap send it ready-made": several
    /// rows are worked out on the phone from what the strap sends, which is how NOOP reads everything.
    private let rows: [LimitRow] = [
        LimitRow(feature: "Live heart rate", spokenFeature: "Live heart rate", whoop4: .full, whoop5: .full),
        LimitRow(feature: "HRV (rMSSD)", spokenFeature: "HRV", whoop4: .full, whoop5: .full),
        LimitRow(feature: "Sleep staging", spokenFeature: "Sleep staging", whoop4: .full, whoop5: .full),
        LimitRow(feature: "Recovery & strain", spokenFeature: "Recovery and strain", whoop4: .full, whoop5: .full),
        // Worked out on the phone from the beat-to-beat stream on every model (`SleepStager.respRateFromRR`,
        // no family branch) and shown as a normal vital, so it is a plain yes. A 4.0 night with over-counted
        // beats (#1331) blanks it, as it blanks HRV.
        LimitRow(feature: "Respiratory rate", spokenFeature: "Respiratory rate", whoop4: .full, whoop5: .full),
        LimitRow(feature: "Stress (on-device)", spokenFeature: "Stress", whoop4: .full, whoop5: .full),
        LimitRow(feature: "Workout detection", spokenFeature: "Workout detection", whoop4: .full, whoop5: .full),
        LimitRow(feature: "Skin temperature", spokenFeature: "Skin temperature", whoop4: .partial, whoop5: .full),
        LimitRow(feature: "Steps", spokenFeature: "Steps", whoop4: .partial, whoop5: .full),
        // 5.0 and MG: the strap's own nightly oxygen saturation, shown on the Blood oxygen tile and never fed into
        // a score (`PuffinExperiment.spo2CandidateDisplayEnabled`, always on here). The 4.0 sends raw light
        // readings only, kept as an instrument, never as a percentage.
        LimitRow(feature: "Blood oxygen (SpO₂ %)", spokenFeature: "Blood oxygen", whoop4: .none, whoop5: .full),
        // MG only: the electrodes sit in the MG's clasp, a plain 5.0 has none. The reading is on by default
        // (`PuffinExperiment.ecgEnabled`) and started by the wearer.
        LimitRow(feature: "ECG", spokenFeature: "ECG", whoop4: .none, whoop5: .none, mg: .full),
        LimitRow(feature: "Blood pressure", spokenFeature: "Blood pressure", whoop4: .none, whoop5: .none),
    ]

    var body: some View {
        ScreenScaffold(title: NoopVisualStyle.skin == .forge ? "What NOOP reads" : "NOOP Limitations",
                       subtitle: NoopVisualStyle.skin == .forge ? "What NOOP reads from each strap, worked out on this device without an account." : "What each WHOOP can read") {
            tableCard
            legendCard
        }
        .pagePicture("checklist", accent: "sensor.tag.radiowaves.forward.fill", tint: .blue)
    }

    // MARK: - Cards

    @ViewBuilder private var tableCard: some View {
        if NoopVisualStyle.skin == .forge {
            // The page already names the table, so the group carries no header of its own.
            SettingsSubGroup { tableRows }
        } else {
            NoopCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text("WHAT NOOP READS").font(StrandFont.overline)
                        .tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textTertiary)
                    tableRows
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The column header and one row per metric, shared by both designs.
    @ViewBuilder private var tableRows: some View {
        // Column header.
        HStack {
            Text("Feature").font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "4.0").font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(width: 44)
            Text(verbatim: "5.0").font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(width: 44)
            Text(verbatim: "MG").font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
                .frame(width: 44)
        }
        ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
            // The new design's card draws the line between its rows itself; a Divider there became a
            // row of its own, at full row height, and left an empty band under every metric.
            if idx > 0 && NoopVisualStyle.skin != .forge { Divider().overlay(StrandPalette.hairline) }
            HStack {
                Text(row.feature).font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                supportCell(row.whoop4)
                supportCell(row.whoop5)
                supportCell(row.mg)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(a11yLabel(row))
        }
    }

    @ViewBuilder private var legendCard: some View {
        if NoopVisualStyle.skin == .forge {
            SettingsSubGroup(title: "Legend", spacing: NoopMetrics.space2) {
                legendRows
            }
        } else {
            NoopCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("LEGEND").font(StrandFont.overline)
                        .tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textTertiary)
                    legendRows
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var legendRows: some View {
        legendRow(.full, "NOOP shows it, read from the strap and worked out on this device")
        legendRow(.partial, "Shown as an estimate on this strap")
        legendRow(.none, "Not from this strap. Blood oxygen can also come from a WHOOP or Health export.")
    }

    private func legendRow(_ state: LimitState, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            supportCell(state)
            Text(label).font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func supportCell(_ state: LimitState) -> some View {
        Image(systemName: state.glyph)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(state.tint)
            .frame(width: 44)
            .accessibilityHidden(true)
    }

    /// VoiceOver line for one row, assembled at runtime from already-localized parts. A plain String (not a
    /// LocalizedStringKey), so it carries no catalog key of its own.
    private func a11yLabel(_ row: LimitRow) -> String {
        "\(row.spokenFeature): WHOOP 4.0 \(row.whoop4.spoken), 5.0 \(row.whoop5.spoken), MG \(row.mg.spoken)"
    }
}
