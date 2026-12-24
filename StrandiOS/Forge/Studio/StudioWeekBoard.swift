#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import StrandDesign
import StrandTraining

// The week board (ui-brief.md §6, owner 2026-12-10: days as rows). Seven rows from the week's first day, each with
// its sessions as cards side by side (stacked at large text sizes). Tap opens a session; long-press lifts it and a
// drop on another day moves it. Days the engine would refuse (too close to a hard day, no time) dim while a session
// is lifted, and a drop there is refused, so the board never shows a week the validator would undo. VoiceOver moves a
// session from its editor's day picker.
//
// Analysis migration required: no.

struct StudioWeekBoard: View {
    /// The week's sessions with their dates, from `StudioPlan.datedWeek(_:)`.
    let days: [(day: String, sessions: [StudioSession])]
    /// Whether a session may move to a day; the engine's spacing and time rules answer it.
    var canMove: (StudioSession, String) -> Bool = { _, _ in true }
    var onOpen: (StudioSession) -> Void = { _ in }
    var onMove: (StudioSession, String) -> Void = { _, _ in }
    var exerciseName: (String) -> String = { $0 }
    var today: String? = nil

    @State private var lifted: StudioSession?
    @State private var target: String?
    @State private var moves = 0

    var body: some View {
        // No card around the week: the session tiles carry the colour, the free days stay quiet between them.
        VStack(spacing: 8) {
            ForEach(Array(days.enumerated()), id: \.element.day) { index, entry in
                row(day: entry.day, sessions: entry.sessions,
                    tomorrow: days.indices.contains(index + 1) ? days[index + 1].sessions.first : nil)
            }
        }
        .sensoryFeedback(.selection, trigger: target)
        .sensoryFeedback(.success, trigger: moves)
    }

    private func row(day: String, sessions: [StudioSession], tomorrow: StudioSession?) -> some View {
        // Only while a lifted session is over the board: a drag cancelled elsewhere leaves no dimmed rows behind.
        let refused = target != nil && (lifted.map { !canMove($0, day) && !sessions.contains($0) } ?? false)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(StudioDateText.weekday(day))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(day == today ? ForgeColor.trainingAccent
                                     : sessions.isEmpty ? ForgeColor.tertiary : ForgeColor.text)
                if day == today {
                    // Today carries a small filled mark instead of its date: where the week stands, at a glance.
                    Text(String(localized: "Today"))
                        .font(.system(.caption2, weight: .bold))
                        .foregroundStyle(ForgeColor.onTrainingAccent)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(ForgeColor.trainingAccent))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text(StudioDateText.numericDay(day))
                        .font(.system(.caption, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(ForgeColor.tertiary)
                        .monospacedDigit()
                }
            }
            .padding(.top, sessions.isEmpty ? 0 : 12)
            .frame(width: 52, alignment: .leading)
            .accessibilityElement(children: .combine)

            if sessions.isEmpty {
                // A free day says what it is for and what comes next (round-2 plan B.4.5), not only that it is empty.
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(ForgeColor.rest)
                        .accessibilityHidden(true)
                    Text(tomorrow.map { String(localized: "Recovery. Tomorrow: \(StudioSessionText.title($0)).") }
                         ?? String(localized: "Rest day"))
                        .font(.system(.subheadline))
                        .foregroundStyle(ForgeColor.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // A free day is a quiet line, not an empty box: the colour stays with the days that train.
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .padding(.horizontal, 4)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 8) { cards(sessions) }
                    VStack(spacing: 8) { cards(sessions) }
                }
            }
        }
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: ForgeRadius.card, style: .continuous)
            .fill(target == day && !refused ? ForgeColor.fill : .clear)
            .padding(-4))
        .opacity(refused ? 0.4 : 1)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            defer { lifted = nil; target = nil }
            guard let id = ids.first, let session = allSessions.first(where: { $0.id == id }),
                  !sessions.contains(session), canMove(session, day) else { return false }
            onMove(session, day)
            moves += 1
            return true
        } isTargeted: { inside in
            if inside { target = day } else if target == day { target = nil }
        }
    }

    @ViewBuilder private func cards(_ sessions: [StudioSession]) -> some View {
        ForEach(sessions) { session in
            Button { onOpen(session) } label: {
                StudioSessionCard(session: session, exerciseName: exerciseName)
            }
            .buttonStyle(.plain)
            .draggable(session.id) {
                StudioSessionCard(session: session, exerciseName: exerciseName, compact: true)
                    .frame(width: 180)
                    .onAppear { lifted = session }
            }
        }
    }

    private var allSessions: [StudioSession] { days.flatMap(\.sessions) }
}

#endif
