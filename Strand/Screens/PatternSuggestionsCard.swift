import SwiftUI
import StrandCore
import StrandDesign

/// Suggestions and experiments on the coach's memory page (memory coach plan 2026-12-12, package 8), shown while the
/// owner shows hidden patterns: an offer with try it, not now and not for me (with an optional reason the coach
/// remembers), a running experiment with its days so far, a result with keep as a habit or let it go, and what was
/// decided before. Android shows the same words (`CoachMemoryPage.kt`, `PatternSuggestionsCard`).
struct PatternSuggestionsCard: View {
    @EnvironmentObject private var repo: Repository
    @AppStorage(PatternSuggestionsText.showKey) private var show = false
    @State private var words: PatternSuggestionsText.Words?
    @State private var asking: String?
    @State private var reason = ""

    var body: some View {
        if show {
            NoopCard(padding: 14, cornerRadius: NoopMetrics.groupedRadius) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(words?.title ?? "").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                    if let words {
                        Text(words.intro).settingsCaption()
                        if words.items.isEmpty {
                            Text(words.empty).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                        }
                        ForEach(words.items, id: \.id) { item in
                            itemView(item, words: words)
                        }
                        Text(words.footnote).settingsCaption()
                    }
                }
            }
            .task { words = await repo.patternSuggestionWords() }
        }
    }

    @ViewBuilder
    private func itemView(_ item: PatternSuggestionsText.Item, words: PatternSuggestionsText.Words) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.label.uppercased()).font(StrandFont.overline).foregroundStyle(color(item.state))
            Text(item.proposal).font(StrandFont.footnote.weight(.semibold)).foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.finding).settingsCaption()
            if let progress = item.progress { Text(progress).settingsCaption() }
            if let result = item.result {
                Text(result).font(StrandFont.footnote).foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let reason = item.reason { Text(verbatim: reason).settingsCaption() }
            if asking == item.id {
                Text(words.reasonPrompt).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                TextField(words.reasonPlaceholder, text: $reason, axis: .vertical)
                    .font(StrandFont.footnote)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    choice(words.send, primary: true) { answer(item, .notForMe, reason: reason) }
                }
            } else if !item.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(item.actions.enumerated()), id: \.offset) { index, raw in
                        if let action = PatternSuggestions.Action(rawValue: raw) {
                            choice(title(action, words: words), primary: index == 0) {
                                if action == .notForMe {
                                    reason = ""
                                    asking = item.id
                                } else {
                                    answer(item, action)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func answer(_ item: PatternSuggestionsText.Item, _ action: PatternSuggestions.Action, reason: String? = nil) {
        Task {
            await repo.answerSuggestion(id: item.id, action: action, reason: reason)
            asking = nil
            words = await repo.patternSuggestionWords()
        }
    }

    private func title(_ action: PatternSuggestions.Action, words: PatternSuggestionsText.Words) -> String {
        switch action {
        case .tryIt: return words.tryIt
        case .notNow: return words.notNow
        case .notForMe: return words.notForMe
        case .stop: return words.stop
        case .keep: return words.keep
        case .drop: return words.drop
        }
    }

    private func color(_ state: String) -> Color {
        switch state {
        case "running", "offered": return StrandPalette.accent
        case "finished", "kept": return StrandPalette.statusPositive
        default: return StrandPalette.textTertiary
        }
    }

    private func choice(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(StrandFont.caption)
                .foregroundStyle(primary ? StrandPalette.surfaceBase : StrandPalette.accent)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(primary ? StrandPalette.accent : StrandPalette.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
