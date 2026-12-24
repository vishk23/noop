#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining
import StrandCore

// The screen after a guided Studio session (round-2 plan B.4.1): the minutes large, what the session did for this
// week's goals, what comes next, and two optional taps, how hard it was (the one session-RPE scale, 1 to 10) and how
// it felt. Saving stores the workout, then the answers; "Not now" stores the workout alone. Nothing is asked twice
// and nothing is required.
//
// Analysis migration required: no.

struct StudioCompletionView: View {
    let session: StudioSession
    let seconds: Int
    /// Nil while the recap loads, or without a plan; the screen then shows the minutes alone.
    let recap: StudioSessionRecap?
    let tint: Color
    var onSave: (StudioCompletionAnswers) -> Void
    var onNotNow: () -> Void
    var exerciseName: (String) -> String = { $0 }
    /// False after the strength logger, which asked the session's effort in its own finish sheet (never ask twice).
    var asksEffort = true
    /// "Best set: 100 kg × 5" after a logged strength session.
    var bestSet: String? = nil

    @State private var effort: Int?
    @State private var feeling: Int?
    @State private var length: Int?
    @State private var sore: Set<BodyCare.Part> = []
    @State private var liked: [String: Bool] = [:]
    @State private var tellingMore = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The recap's minutes when it timed the session (a guided player), else the session's own length: the recap
    /// of a logged workout has no player and counts zero.
    private var minutes: Int { StudioCompletionLogic.minutes(recap: recap, seconds: seconds) }

    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    hero
                    if let recap, !recap.goals.isEmpty { goalLines(recap.goals) }
                    if let next = recap?.next { nextLine(next) }
                    if asksEffort { StudioEffortPicker(value: $effort, tint: tint) }
                    feelingPicker
                    tellMore
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            buttons
        }
        .sensoryFeedback(.success, trigger: shown)
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(.easeOut(duration: 0.6).delay(0.15)) { shown = true } }
        }
    }

    // MARK: Parts

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The moment of the finish on the session's own photo: its name, "Well done." and the minutes, big.
            StudioPhotoHeader(photo: StudioKind.photo(session.family), eyebrow: StudioSessionText.title(session),
                              title: String(localized: "Well done."),
                              figures: [(StudioStrategyText.duration(minutes),
                                         String(localized: "studio.hero.length", defaultValue: "length"))],
                              height: 240)
                .clipShape(RoundedRectangle(cornerRadius: ForgeRadius.card, style: .continuous))
                .scaleEffect(shown || reduceMotion ? 1 : 0.96)
                .opacity(shown || reduceMotion ? 1 : 0)
            if let facts = factsLine {
                Text(facts).font(ForgeFont.body).foregroundStyle(ForgeColor.secondary)
            }
            if let bestSet {
                Text(bestSet).font(ForgeFont.body.weight(.semibold)).foregroundStyle(ForgeColor.text)
            }
            if recap?.isFirst == true {
                Text(String(localized: "Your first session in this plan."))
                    .font(ForgeFont.body).foregroundStyle(ForgeColor.text)
            }
        }
    }

    /// "6 of 6 steps · 82 % in your pulse range", each half only when it is known.
    private var factsLine: String? {
        guard let recap else { return nil }
        var parts: [String] = []
        if let done = recap.stepsDone, let total = recap.stepsTotal {
            parts.append(String(localized: "\(done) of \(total) steps"))
        }
        if let percent = recap.inBandPercent {
            parts.append(String(localized: "\(percent) % in your pulse range"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func goalLines(_ lines: [StudioSessionRecap.GoalLine]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(lines, id: \.goal.id) { line in
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "\(line.done) of \(line.planned) sessions for \(StudioGoalText.title(line.goal)) this week"))
                        .font(ForgeFont.body).foregroundStyle(ForgeColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                    progress(Double(line.done) / Double(max(1, line.planned)))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The week's share for one goal, grown once when the screen appears (faded in under Reduce Motion).
    private func progress(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(ForgeColor.separator)
                Capsule().fill(tint)
                    .frame(width: proxy.size.width * min(1, max(0, fraction)) * (shown || reduceMotion ? 1 : 0))
            }
        }
        .frame(height: 8)
        .opacity(reduceMotion && !shown ? 0 : 1)
        .accessibilityHidden(true)
    }

    private func nextLine(_ next: StudioSessionRecap.Next) -> some View {
        Label(String(localized: "Next: \(StudioDateText.weekday(next.day)), \(StudioSessionText.title(next.session))"),
              systemImage: "arrow.forward.circle")
            .font(ForgeFont.body)
            .foregroundStyle(ForgeColor.secondary)
    }

    private static let feelings: [(value: Int, word: String)] = [
        (-2, String(localized: "studio.feeling.rough", defaultValue: "Rough")),
        (-1, String(localized: "studio.feeling.meh", defaultValue: "Meh")),
        (0, String(localized: "studio.feeling.okay", defaultValue: "Okay")),
        (1, String(localized: "studio.feeling.good", defaultValue: "Good")),
        (2, String(localized: "studio.feeling.great", defaultValue: "Great")),
    ]

    private var feelingPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "How did it feel?"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(ForgeColor.text)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(Self.feelings, id: \.value) { option in
                    let selected = feeling == option.value
                    Button {
                        feeling = selected ? nil : option.value
                    } label: {
                        Text(option.word)
                            .font(.system(.callout, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selected ? ForgeColor.onAccent : ForgeColor.text)
                            .background(Capsule().fill(selected ? tint : ForgeColor.raised))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: feeling)
        }
    }

    /// "Tell me more" (round-2 plan B.2.5, B.2.6): the length and a sore spot, folded away until asked for.
    @ViewBuilder private var tellMore: some View {
        if tellingMore {
            VStack(alignment: .leading, spacing: 20) {
                if case .strength(let strength) = session.content, !strength.exercises.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(String(localized: "The exercises"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(ForgeColor.text)
                        ForEach(strength.exercises, id: \.id) { ex in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(exerciseName(ex.exerciseId)).font(ForgeFont.body).foregroundStyle(ForgeColor.text)
                                HStack(spacing: 8) {
                                    chip(String(localized: "Like it"), selected: liked[ex.exerciseId] == true) {
                                        liked[ex.exerciseId] = liked[ex.exerciseId] == true ? nil : true
                                    }
                                    chip(String(localized: "Don't like it"), selected: liked[ex.exerciseId] == false) {
                                        liked[ex.exerciseId] = liked[ex.exerciseId] == false ? nil : false
                                    }
                                }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "Length"))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(ForgeColor.text)
                    HStack(spacing: 8) {
                        chip(String(localized: "Too short"), selected: length == -1) { length = length == -1 ? nil : -1 }
                        chip(String(localized: "Too long"), selected: length == 1) { length = length == 1 ? nil : 1 }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "Something hurt?"))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(ForgeColor.text)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(BodyCare.Part.allCases, id: \.self) { part in
                            chip(TrainingFlagshipText.part(part), selected: sore.contains(part)) {
                                if sore.contains(part) { sore.remove(part) } else { sore.insert(part) }
                            }
                        }
                    }
                    if !sore.isEmpty {
                        Text(String(localized: "The plan spares it for two weeks and asks again after."))
                            .font(ForgeFont.caption)
                            .foregroundStyle(ForgeColor.secondary)
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: length)
            .transition(.opacity)
        } else {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { tellingMore = true }
            } label: {
                Label(String(localized: "Tell me more"), systemImage: "plus.circle")
                    .font(.system(.callout, weight: .semibold))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(tint)
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(.callout, weight: selected ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? ForgeColor.onAccent : ForgeColor.text)
                .background(Capsule().fill(selected ? tint : ForgeColor.raised))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button {
                onSave(StudioCompletionAnswers(effort: effort, feeling: feeling, length: length, sore: sore, liked: liked))
            } label: {
                Text(String(localized: "Save session"))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(ForgeColor.onTrainingAccent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(ForgeColor.trainingAccent))
                    .contentShape(Capsule())
            }
            .buttonStyle(StudioPressStyle())
            Button(action: onNotNow) {
                Text(String(localized: "Not now"))
                    .font(.system(.callout))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(ForgeColor.secondary)
        }
    }
}

/// How hard a whole session was, on the session-RPE scale (1 to 10, Foster 2001): two rows of five circles, the ends
/// named. Tapping the chosen value again clears it.
struct StudioEffortPicker: View {
    @Binding var value: Int?
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "How hard was it?"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(ForgeColor.text)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach([1, 6], id: \.self) { start in
                    GridRow {
                        ForEach(start..<(start + 5), id: \.self) { n in circle(n) }
                    }
                }
            }
            HStack {
                Text(String(localized: "Easy"))
                Spacer()
                Text(String(localized: "All out"))
            }
            .font(ForgeFont.caption)
            .foregroundStyle(ForgeColor.secondary)
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func circle(_ n: Int) -> some View {
        let selected = value == n
        return Button {
            value = selected ? nil : n
        } label: {
            Text("\(n)")
                .font(.system(.body, design: .rounded, weight: selected ? .bold : .medium))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? ForgeColor.onAccent : ForgeColor.text)
                .background(Circle().fill(selected ? tint : ForgeColor.raised).frame(width: 44, height: 44))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Effort \(n) of 10"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// After the strength logger saves a routine of the followed Studio plan, the Studio's completion screen in place of
/// the workout summary (round-2 plan B.4.1, S51): the minutes, the best set, the week's goal lines, what comes next,
/// how it felt and "Tell me more". The workout is already stored and its effort was asked in the logger, so "Not now"
/// only closes; "See the workout" opens the summary. A routine from no Studio session shows the summary as before.
struct StudioLoggedCompletionGate<Summary: View>: View {
    let workout: NativeWorkout
    @ViewBuilder var summary: () -> Summary
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    @StateObject private var studio = StudioController()
    @State private var match: (plan: StudioPlan, week: Int, session: StudioSession)?
    @State private var recap: StudioSessionRecap?
    @State private var loaded = false
    @State private var showsSummary = false
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    var body: some View {
        Group {
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let match, !showsSummary {
                StudioCompletionView(session: match.session, seconds: max(0, workout.endedAt - workout.startedAt),
                                     recap: recap, tint: StudioKind.tint(.strength).color,
                                     onSave: { answers in
                                         Task {
                                             await studio.recordAnswers(answers, session: match.session,
                                                                        plan: match.plan, week: match.week, repo: repo)
                                         }
                                         dismiss()
                                     },
                                     onNotNow: { dismiss() },
                                     exerciseName: studio.exerciseName, asksEffort: false, bestSet: bestSet)
                    .padding(24)
                    .safeAreaInset(edge: .top) {
                        HStack {
                            Spacer()
                            Button(String(localized: "See the workout")) { showsSummary = true }
                                .font(.system(.callout, weight: .semibold)).foregroundStyle(ForgeColor.secondary)
                                .frame(minHeight: 44).padding(.horizontal, 24)
                        }
                    }
                    .background(ForgeColor.guidedStage.ignoresSafeArea())
                    .environment(\.colorScheme, .dark)
            } else {
                summary()
            }
        }
        .task {
            await studio.load(repo: repo)
            if let plan = studio.active,
               let found = StudioCompletionLogic.session(ofRoutines: workout.routineIds, in: plan) {
                match = (plan, found.week, found.session)
            }
            if let match {
                recap = await studio.recap(match.session, plan: match.plan, week: match.week, player: nil, repo: repo)
                // The workout is stored, so its planned row is done whatever the wearer answers: Not now and a swipe
                // down leave it done like Save does, with no answers and no feedback rows. After the recap, which
                // counts this session itself.
                await studio.recordAnswers(StudioCompletionAnswers(), session: match.session, plan: match.plan,
                                           week: match.week, repo: repo)
            }
            loaded = true
        }
    }

    /// The heaviest completed work set, in the wearer's unit.
    private var bestSet: String? {
        guard let best = StudioCompletionLogic.bestSet(workout) else { return nil }
        let kg = best.kg, reps = best.reps
        let imperial = UnitSystem(rawValue: unitSystemRaw) == .imperial
        let mass = Measurement(value: kg, unit: UnitMass.kilograms).converted(to: imperial ? .pounds : .kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1))))
        return String(localized: "Best set: \(mass) × \(reps)")
    }
}
#endif
