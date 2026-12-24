import SwiftUI
import StrandDesign

// MARK: - Workout summary pieces
//
// Shared by the strength and the cardio summary so both end a session the same way: the session's
// name and its time centred on the wrist, where the round display has the most width, then the
// figures as label and value rows in one tile, held inside the system margins.

/// The top of a summary: the sport's symbol and name, the time large, and what that time is.
struct WatchSummaryHero: View {
    let title: String
    let symbol: String
    let time: String
    let caption: String

    var body: some View {
        VStack(spacing: 2) {
            Label(title, systemImage: symbol)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.training)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(time)
                .font(ForgeWatchPalette.Font.hero)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.effort)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }
}

/// One figure of a summary: what it is on the left, the value on the right.
struct WatchSummaryRow: Identifiable {
    let id: String
    let value: String

    init(_ title: String, _ value: String?) {
        self.id = title
        self.value = value ?? "–"
    }
}

/// The figures of a summary in one tile, a hairline between rows.
struct WatchSummaryRows: View {
    let rows: [WatchSummaryRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.id)
                        .font(ForgeWatchPalette.Font.label)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 6)
                    Text(row.value)
                        .font(ForgeWatchPalette.Font.label.weight(.semibold))
                        .foregroundStyle(ForgeWatchPalette.primaryText)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
                if row.id != rows.last?.id {
                    Rectangle().fill(ForgeWatchPalette.hairline).frame(height: 0.5)
                }
            }
        }
        .padding(.horizontal, ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile,
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }
}

/// The closing note and Done of a summary, centred.
struct WatchSummaryFooter: View {
    let note: Text
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            note
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Button(action: onDone) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .buttonStyle(.watchAction(ForgeWatchPalette.training))
            .watchPrimaryHandGesture()
        }
    }
}
