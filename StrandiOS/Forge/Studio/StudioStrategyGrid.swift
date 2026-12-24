#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining
import StrandCore

// The strategy choice (ui-brief.md, focal moment 2; owner 2026-12-10: a comparison grid). Goals are rows in their
// rank order, the three ways to train are columns, each cell a coverage bar with a word. Under each column: hours a
// week, sessions a week and what that way gives up. One column is chosen; Balanced starts chosen.
//
// Analysis migration required: no.

/// The chosen way first (round-2 plan B.4.4): the suggestion as one card with the week's hours as its figure, why in a
/// sentence and each goal's share as a bar. The three ways side by side stay one tap away, under it.
struct StudioStrategyHero: View {
    let goals: [StudioGoal]
    let candidate: StudioCandidate
    let recommended: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The way on the leading goal's photo, its week's time and sessions as the figures: the choice looks like
            // the plan it will make. The photo is the card's top edge to edge, not a card inside the card.
            StudioPhotoHeader(photo: goals.first.map(StudioGoalText.photo) ?? "goalPhoto_fitness",
                              title: StudioStrategyLogic.heroTitle(candidate, goals: goals, recommended: recommended),
                              figures: [(StudioStrategyText.duration(candidate.weeklyMinutes),
                                         String(localized: "studio.hero.perWeek", defaultValue: "per week")),
                                        ("\(candidate.plan.week(0).count)",
                                         String(localized: "studio.hero.sessions", defaultValue: "sessions"))],
                              height: 200)
                .contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 16) {
            if let reason = StudioStrategyText.heroReason(candidate, leading: goals.first.map(StudioGoalText.title)) {
                Text(reason)
                    .font(ForgeFont.body)
                    .foregroundStyle(ForgeColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(goals, id: \.id) { goal in
                    let coverage = candidate.outlooks.first { $0.goalId == goal.id }?.coverage ?? 0
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Image(systemName: StudioGoalText.symbol(goal))
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(StudioGoalText.tint(goal).color)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(StudioGoalText.title(goal))
                                .font(ForgeFont.body)
                                .foregroundStyle(ForgeColor.text)
                            Spacer(minLength: 8)
                            Text(StudioGoalText.coverageWord(coverage))
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(ForgeColor.secondary)
                        }
                        StudioMeterBar(value: coverage, tint: StudioGoalText.tint(goal).color)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ForgeColor.card)
        .clipShape(RoundedRectangle(cornerRadius: ForgeRadius.card, style: .continuous))
    }
}

struct StudioStrategyGrid: View {
    let goals: [StudioGoal]
    let candidates: [StudioCandidate]
    @Binding var chosen: StudioStrategy.Kind
    /// What each way would do to AgeLess; empty without an age in the profile, and then the row is left out.
    var ageLess: [StudioStrategy.Kind: StudioAgeLess.Gain] = [:]

    @ScaledMetric(relativeTo: .caption) private var goalColumn: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ForEach(goals, id: \.id) { goal in
                goalRow(goal)
            }
            if !ageLess.isEmpty { ageLessRow }
            footer
        }
        // The chosen way stands as a raised column behind its cells, so the eye reads one column top to bottom.
        .background(alignment: .topLeading) { columnHighlight }
        .forgeCard(radius: ForgeRadius.card, padding: 12)
        .sensoryFeedback(.selection, trigger: chosen)
        .animation(reduceMotion ? nil : .spring(duration: 0.35), value: chosen)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var columnHighlight: some View {
        HStack(spacing: 6) {
            Color.clear.frame(width: goalColumn)
            ForEach(candidates, id: \.strategy) { candidate in
                RoundedRectangle(cornerRadius: ForgeRadius.inner, style: .continuous)
                    .fill(candidate.strategy == chosen ? ForgeColor.trainingAccent.opacity(ForgeOpacity.wash)
                                                       : Color.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Color.clear.frame(width: goalColumn, height: 1)
            ForEach(candidates, id: \.strategy) { candidate in
                Button { chosen = candidate.strategy } label: {
                    VStack(spacing: 6) {
                        Image(systemName: chosen == candidate.strategy ? "checkmark.circle.fill" : "circle")
                            .font(.system(.body, weight: .semibold))
                            .foregroundStyle(chosen == candidate.strategy ? ForgeColor.trainingAccent
                                                                         : ForgeColor.tertiary)
                        Text(StudioStrategyText.name(candidate.strategy))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(ForgeColor.text)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StudioStrategyText.name(candidate.strategy))
                .accessibilityAddTraits(chosen == candidate.strategy ? .isSelected : [])
            }
        }
        .padding(.bottom, 8)
    }

    private func goalRow(_ goal: StudioGoal) -> some View {
        HStack(alignment: .center, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: StudioGoalText.symbol(goal))
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(StudioGoalText.tint(goal).color)
                    .frame(width: 16)
                Text(StudioGoalText.title(goal))
                    .font(.system(.caption))
                    .foregroundStyle(ForgeColor.text)
                    .lineLimit(3)
            }
            .frame(width: goalColumn, alignment: .leading)
            ForEach(candidates, id: \.strategy) { candidate in
                cell(coverage: candidate.outlooks.first { $0.goalId == goal.id }?.coverage ?? 0,
                     tint: StudioGoalText.tint(goal).color, chosen: chosen == candidate.strategy)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(StudioStrategyText.name(candidate.strategy)), \(StudioGoalText.title(goal))")
                    .accessibilityValue(StudioGoalText.coverageWord(
                        candidate.outlooks.first { $0.goalId == goal.id }?.coverage ?? 0))
            }
        }
        .padding(.vertical, 12)
    }

    private var ageLessRow: some View {
        HStack(alignment: .center, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "hourglass")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(ForgeColor.charge)
                    .frame(width: 16)
                Text(String(localized: "AgeLess"))
                    .font(.system(.caption))
                    .foregroundStyle(ForgeColor.text)
            }
            .frame(width: goalColumn, alignment: .leading)
            ForEach(candidates, id: \.strategy) { candidate in
                let gain = ageLess[candidate.strategy]
                Text(gain.map(StudioAgeLessText.cell) ?? "–")
                    .font(.system(.caption2, weight: chosen == candidate.strategy ? .semibold : .regular))
                    .foregroundStyle(chosen == candidate.strategy ? ForgeColor.text : ForgeColor.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { chosen = candidate.strategy }
                    .accessibilityLabel("\(StudioStrategyText.name(candidate.strategy)), \(String(localized: "AgeLess"))")
                    .accessibilityValue(gain.map(StudioAgeLessText.cell) ?? "")
            }
        }
        .padding(.vertical, 12)
    }

    private func cell(coverage: Double, tint: Color, chosen: Bool) -> some View {
        VStack(spacing: 4) {
            StudioMeterBar(value: coverage, tint: tint)
                .opacity(chosen ? 1 : 0.5)
            Text(StudioGoalText.coverageWord(coverage))
                .font(.system(.caption2, weight: chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? ForgeColor.text : ForgeColor.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Per week")).font(.system(.caption2)).foregroundStyle(ForgeColor.secondary)
            }
            .frame(width: goalColumn, alignment: .leading)
            ForEach(candidates, id: \.strategy) { candidate in
                VStack(spacing: 4) {
                    Text(hours(candidate.weeklyMinutes))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(ForgeColor.text)
                        .contentTransition(.numericText())
                    Text(String(localized: "\(sessionCount(candidate)) sessions"))
                        .font(.system(.caption2))
                        .foregroundStyle(ForgeColor.secondary)
                    if let lessFor = givesUp(candidate) {
                        Text(lessFor)
                            .font(.system(.caption2))
                            .foregroundStyle(ForgeColor.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
                .onTapGesture { chosen = candidate.strategy }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 12)
    }

    private func hours(_ minutes: Int) -> String { StudioStrategyText.hours(minutes) }

    /// Sessions in the plan's first full week.
    private func sessionCount(_ candidate: StudioCandidate) -> Int { StudioStrategyLogic.sessionCount(candidate) }

    /// The goals this way gives clearly less than the best of the three does: what choosing it costs. A goal every
    /// way holds back (a short week) is not a cost of one of them, and the conflict line under the grid says so.
    private func givesUp(_ candidate: StudioCandidate) -> String? {
        StudioStrategyLogic.givesUp(candidate, candidates: candidates, goals: goals)
    }
}

#endif
