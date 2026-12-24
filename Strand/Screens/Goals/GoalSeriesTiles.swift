import SwiftUI
import StrandDesign
import StrandAnalytics

/// The last weeks or months of a goal as a grid of tiles, oldest first (design round 2026-12-05). Each tile
/// carries the period's own amount, so the series reads as "how many each week" rather than as bars of a
/// share nobody can name: reached periods are filled in the goal's colour, "almost" ones tinted, missed ones
/// grey, paused ones dashed, and the running period is outlined. Tapping a tile selects it, as the columns did.
struct GoalSeriesTiles: View {
    struct Tile: Identifiable {
        let id: String
        let value: String
        let outcome: PeriodOutcome?
        /// The period's amount against its target, 0…1. A missed period fills its tile that far, so a week
        /// at five of six nights reads as nearly there and one at zero as empty, rather than both grey.
        var fraction: Double? = nil
        var isCurrent = false
        /// What VoiceOver reads: the period's dates, its amount against its target and the verdict.
        var spoken: String = ""
    }

    let tiles: [Tile]
    let tint: Color
    @Binding var selection: String?
    var isWeek = true

    private let perRow = 6

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            grid
            // The grid's time anchor: where it starts and that the outlined tile is now.
            HStack {
                if let first = tiles.first, !first.isCurrent, let date = PeriodGoalTracker.date(first.id, calendar: TrainingPreferences.weekCalendar) {
                    Text(date.formatted(.dateTime.day().month(.abbreviated)))
                }
                Spacer(minLength: NoopMetrics.space2)
                Text(isWeek ? "This week" : "This month")
            }
            .font(StrandFont.caption)
            .foregroundStyle(StrandPalette.textTertiary)
            .accessibilityHidden(true)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopMetrics.space2), count: perRow),
                  spacing: NoopMetrics.space2) {
            ForEach(tiles) { tile in
                Button {
                    guard !tile.isCurrent else { return }
                    withAnimation(StrandMotion.fade) { selection = selection == tile.id ? nil : tile.id }
                } label: {
                    face(tile)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(tile.spoken.isEmpty ? tile.value : tile.spoken))
                .accessibilityAddTraits(selection == tile.id ? .isSelected : [])
            }
        }
    }

    private func face(_ tile: Tile) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let selected = selection == tile.id
        return fill(tile, shape)
            .frame(height: 34)
            .overlay {
                Text(tile.value)
                    .font(StrandFont.rounded(15, weight: tile.outcome == .achieved ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, NoopMetrics.spaceHalf)
                    .foregroundStyle(foreground(tile))
            }
            .overlay {
                if tile.isCurrent {
                    shape.strokeBorder(tint, lineWidth: 1.5)
                } else if tile.outcome == .protected || tile.outcome == .noData {
                    shape.strokeBorder(StrandPalette.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if selected { shape.strokeBorder(StrandPalette.textPrimary, lineWidth: 2) }
            }
            .contentShape(shape)
    }

    @ViewBuilder
    private func fill(_ tile: Tile, _ shape: RoundedRectangle) -> some View {
        if tile.isCurrent {
            shape.fill(tint.opacity(0.1))
        } else {
            switch tile.outcome {
            case .achieved: shape.fill(tint)
            case .almost, .missed: partial(tile.fraction ?? 0, shape)
            default: shape.fill(Color.clear)
            }
        }
    }

    /// A grey tile filled from the bottom as far as the period got.
    private func partial(_ fraction: Double, _ shape: RoundedRectangle) -> some View {
        shape.fill(StrandPalette.textTertiary.opacity(0.12))
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    Rectangle().fill(tint.opacity(0.4))
                        .frame(height: proxy.size.height * min(1, max(0, fraction)))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .clipShape(shape)
    }

    private func foreground(_ tile: Tile) -> Color {
        if tile.isCurrent { return tint }
        switch tile.outcome {
        case .achieved: return StrandPalette.onDarkPrimary
        case .almost, .missed: return StrandPalette.textPrimary
        default: return StrandPalette.textSecondary
        }
    }
}
