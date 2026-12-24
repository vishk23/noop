import SwiftUI
import StrandDesign

/// The owner's hidden pattern list on the coach's memory page (memory coach plan 2026-12-12, package 5): off until the
/// owner switches it on; each find in words with how the days since judged it, and "Did you know that already?".
/// Android shows the same words (`CoachMemoryPage.kt`, `HiddenPatternsCard`).
struct HiddenPatternsCard: View {
    @EnvironmentObject private var repo: Repository
    @AppStorage(HiddenPatternsCard.showKey) private var show = false
    @State private var words: HiddenPatternsText.Words?

    static let showKey = "coach.patterns.show"

    var body: some View {
        NoopCard(padding: 14, cornerRadius: NoopMetrics.groupedRadius) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $show) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words?.toggle ?? "").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        Text(words?.toggleCaption ?? "").settingsCaption()
                    }
                }
                .tint(StrandPalette.accent)
                if show, let words {
                    Text(words.intro).settingsCaption()
                    if words.rows.isEmpty {
                        Text(words.empty).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                    ForEach(words.rows, id: \.id) { row in
                        HiddenPatternRowView(row: row, words: words) { knew in
                            Task {
                                await repo.setHiddenPatternReaction(id: row.id, knew: knew)
                                self.words = await repo.hiddenPatternWords()
                            }
                        }
                    }
                    Text(words.footnote).settingsCaption()
                }
            }
        }
        .task { words = await repo.hiddenPatternWords() }
    }
}

private struct HiddenPatternRowView: View {
    let row: HiddenPatternsText.Row
    let words: HiddenPatternsText.Words
    let answer: (Bool) -> Void

    private var stateColor: Color {
        switch row.state {
        case "confirmed": return StrandPalette.statusPositive
        case "rejected": return StrandPalette.textTertiary
        default: return StrandPalette.accent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.stateLabel.uppercased())
                .font(StrandFont.overline).foregroundStyle(stateColor)
            Text(row.sentence).font(StrandFont.footnote).foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(row.detail).settingsCaption()
            if let note = row.note { Text(note).settingsCaption() }
            if row.state != "rejected" {
                HStack(spacing: 12) {
                    Text(words.question).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    Spacer(minLength: 4)
                    choice(words.knew, selected: row.reaction == "knew") { answer(true) }
                    choice(words.new, selected: row.reaction == "new") { answer(false) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(StrandFont.caption)
                .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.accent)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(selected ? StrandPalette.accent : StrandPalette.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
