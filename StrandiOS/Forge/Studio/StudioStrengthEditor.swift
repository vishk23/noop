#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining

// The strength editor (ui-brief.md §6): exercise rows; a tap opens the exercise's sets as a compact table (kind,
// repetitions, reps in reserve, load, tempo) with its rest. Swipe deletes, the row's menu moves it up or down, and two
// neighbours can be joined into a superset, shown by a link glyph between them. Simple mode speaks of "leave 2 in the
// tank"; Detailed shows RIR, tempo and the share of the estimated max.
//
// Analysis migration required: no.

struct StudioStrengthEditor: View {
    @Binding var session: StudioSession
    let detailed: Bool
    let exercises: [TrainingExercise]
    /// The plan's setup, for the swap list (equipment, style, avoided, spared parts); nil offers no swap.
    var setup: StudioSetup? = nil
    /// A swap for every week of the plan; nil keeps swaps to this week.
    var onSwapWholePlan: ((StudioExercise, StudioSwapChoice) -> Void)? = nil
    /// "Like it" (true) or "don't like it" (false) for an exercise id; nil hides both (round-2 plan B.2.4).
    var onRate: ((String, Bool) -> Void)? = nil

    /// What the sheet shows above the exercises (its photo header), scrolled with them.
    var top: AnyView? = nil
    @State private var open: String?
    @State private var disliking = false
    @State private var why: StudioExercise?
    @State private var swapping: StudioExercise?
    @State private var adding = false

    private var strength: StudioStrength { StudioStrengthEdit.strength(session) }

    private func name(_ id: String) -> String { exercises.first { $0.id == id }.map { ExerciseNameText.title($0) } ?? id }

    var body: some View {
        List {
            if let top {
                Section {
                    top.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            ForEach(Array(strength.exercises.enumerated()), id: \.element.id) { index, exercise in
                Section {
                    exerciseRow(exercise, index: index)
                    if open == exercise.id { setTable(index: index) }
                } footer: {
                    if index + 1 < strength.exercises.count { supersetToggle(index: index) }
                }
            }
            Section {
                Button { adding = true } label: {
                    Label(String(localized: "Add exercise"), systemImage: "plus.circle.fill")
                        .font(.system(.callout, weight: .semibold))
                }
            }
        }
        .sheet(item: $why) { ex in StudioWhySheet(exercise: ex, name: name(ex.exerciseId)) }
        .sheet(item: $swapping) { ex in
            if let setup {
                StudioSwapSheet(exercise: ex, session: session, setup: setup, catalogue: exercises, held: held,
                                canChangeWholePlan: onSwapWholePlan != nil, dislikes: disliking) { choice in
                    swap(ex, choice)
                }
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                TrainingExerciseLibraryView(exercises: exercises, mode: .addToRoutine, onPick: { e in
                    adding = false
                    add(e)
                })
            }
            .tint(ForgeColor.trainingAccent)
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 0, for: .scrollContent)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .animation(.snappy, value: open)
    }

    private func exerciseRow(_ exercise: StudioExercise, index: Int) -> some View {
        Button { open = open == exercise.id ? nil : exercise.id } label: {
            HStack(spacing: 14) {
                // The exercise's own picture, large, with its place in the session on it (design round 2026-12-11).
                picture(exercise)
                    .overlay(alignment: .topLeading) {
                        Text("\(index + 1)")
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(minWidth: 22, minHeight: 22)
                            .background(StudioTileBackground(tint: StudioKind.tint(.strength).color, radius: 11))
                            .offset(x: -6, y: -6)
                            .accessibilityHidden(true)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name(exercise.exerciseId))
                        .font(.system(.body, design: .rounded, weight: .bold))
                        .foregroundStyle(ForgeColor.text)
                        .lineLimit(2)
                    Text(summary(exercise))
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(ForgeColor.secondary)
                    StudioReasonChip(exercise: exercise) { why = exercise }
                        .padding(.top, 2)
                }
                Spacer(minLength: 8)
                Image(systemName: open == exercise.id ? "chevron.up" : "chevron.down")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ForgeColor.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            if setup != nil {
                Button { disliking = false; swapping = exercise } label: { Label(String(localized: "Swap"), systemImage: "arrow.left.arrow.right") }
                    .tint(StudioKind.tint(.strength).color)
            }
        }
        .swipeActions {
            Button(role: .destructive) {
                StudioStrengthEdit.delete(at: index, in: &session)
            } label: { Label(String(localized: "Delete"), systemImage: "trash") }
        }
        .contextMenu {
            if let onRate {
                Button { onRate(exercise.exerciseId, true) } label: {
                    Label(String(localized: "Like it"), systemImage: "hand.thumbsup")
                }
                Button {
                    onRate(exercise.exerciseId, false)
                    if setup != nil { disliking = true; swapping = exercise }
                } label: { Label(String(localized: "Don't like it"), systemImage: "hand.thumbsdown") }
            }
            if index > 0 {
                Button { move(index, by: -1) } label: { Label(String(localized: "Move up"), systemImage: "arrow.up") }
            }
            if index + 1 < strength.exercises.count {
                Button { move(index, by: 1) } label: { Label(String(localized: "Move down"), systemImage: "arrow.down") }
            }
        }
        .accessibilityHint(String(localized: "Shows the sets"))
    }

    @ViewBuilder private func picture(_ exercise: StudioExercise) -> some View {
        if let e = exercises.first(where: { $0.id == exercise.exerciseId }) {
            TrainingExercisePicture(exercise: e, side: 64, outlined: false)
        } else {
            StudioDeepSymbol(symbol: "dumbbell.fill", tint: StudioKind.tint(.strength).color, size: 64)
        }
    }

    /// Exercises a joint report holds back for now (`ExerciseSwap.held`, 14 days), as in the old planner.
    private var held: Set<String> { StudioStrengthEdit.held() }

    private func swap(_ ex: StudioExercise, _ choice: StudioSwapChoice) {
        // The session in the sheet changes either way, so Done keeps it; the whole plan follows through the callback.
        StudioStrengthEdit.swap(entryId: ex.id, to: choice.exerciseId, in: &session)
        if choice.scope == .wholePlan { onSwapWholePlan?(ex, choice) }
    }

    private func add(_ e: TrainingExercise) { StudioStrengthEdit.add(exerciseId: e.id, in: &session) }

    private func move(_ index: Int, by offset: Int) { StudioStrengthEdit.move(index, by: offset, in: &session) }

    /// "3 × 6–8 · 2 in the tank · 2:30 rest"
    private func summary(_ exercise: StudioExercise) -> String { StudioStrengthEdit.summary(exercise, detailed: detailed) }

    // MARK: Sets

    @ViewBuilder private func setTable(index: Int) -> some View {
        let exercise = strength.exercises[index]
        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { s, entry in
            StudioSetRow(set: Binding(get: { strength.exercises[index].sets[s] }, set: { value in
                StudioStrengthEdit.replaceSet(exercise: index, set: s, with: value, in: &session)
            }), number: s + 1, detailed: detailed)
        }
        .onDelete { offsets in
            StudioStrengthEdit.deleteSets(exercise: index, offsets: offsets, in: &session)
        }
        HStack {
            Button {
                StudioStrengthEdit.addSet(exercise: index, in: &session)
            } label: { Label(String(localized: "Add set"), systemImage: "plus") }
            .buttonStyle(.borderless)
            Spacer()
            Stepper(value: Binding(get: { exercise.restSeconds }, set: { value in
                StudioStrengthEdit.setRest(exercise: index, seconds: value, in: &session)
            }), in: StudioStrengthEdit.restRange, step: StudioStrengthEdit.restStep) {
                Text(String(localized: "Rest \(StudioStepText.length(.seconds(exercise.restSeconds)))"))
                    .font(.system(.footnote)).monospacedDigit()
            }
            .fixedSize()
        }
    }

    // MARK: Supersets

    /// Joins this exercise with the next one (or parts them). Shown between the two, as a link glyph and a word.
    private func supersetToggle(index: Int) -> some View {
        let joined = StudioStrengthEdit.joined(strength.exercises, at: index)
        return Button {
            StudioStrengthEdit.toggleSuperset(at: index, in: &session)
        } label: {
            Label(joined ? String(localized: "Superset with the next") : String(localized: "Join as superset"),
                  systemImage: joined ? "link" : "link.badge.plus")
                .font(.system(.caption, weight: joined ? .semibold : .regular))
                .foregroundStyle(joined ? StudioKind.tint(.strength).color : ForgeColor.secondary)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 2)
    }
}

/// One set as a compact row: kind, repetitions, reserve, load and (Detailed) tempo.
struct StudioSetRow: View {
    @Binding var set: StudioSet
    let number: Int
    let detailed: Bool

    var body: some View {
        DisclosureGroup {
            Picker(String(localized: "Kind"), selection: $set.kind) {
                ForEach(StudioSet.Kind.allCases, id: \.self) { Text(StudioSetText.kind($0)).tag($0) }
            }
            Stepper(value: Binding(get: { StudioSetEdit.repsMin(set) }, set: { StudioSetEdit.setRepsMin($0, in: &set) }),
                    in: StudioSetEdit.repsRange) {
                row(String(localized: "Reps from"), "\(StudioSetEdit.repsMin(set))")
            }
            Stepper(value: Binding(get: { StudioSetEdit.repsMax(set) }, set: { StudioSetEdit.setRepsMax($0, in: &set) }),
                    in: StudioSetEdit.repsRange) {
                row(String(localized: "Reps to"), "\(StudioSetEdit.repsMax(set))")
            }
            Stepper(value: Binding(get: { StudioSetEdit.rir(set) }, set: { set.rir = $0 }),
                    in: StudioSetEdit.rirRange, step: StudioSetEdit.rirStep) {
                row(detailed ? String(localized: "Reps in reserve") : String(localized: "In the tank"),
                    StudioSetEdit.rirText(set))
            }
            if detailed {
                Stepper(value: Binding(get: { StudioSetEdit.percent(set) }, set: { set.percent1RM = $0 }),
                        in: StudioSetEdit.percentRange, step: StudioSetEdit.percentStep) {
                    row(String(localized: "Of your max"), StudioSetEdit.percentText(set))
                }
                TextField(String(localized: "Tempo, e.g. 3-1-1"), text: Binding(get: { set.tempo ?? "" },
                                                                                  set: { StudioSetEdit.setTempo($0, in: &set) }))
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
            }
        } label: {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(ForgeColor.secondary)
                    .frame(width: 20)
                    .monospacedDigit()
                Text(StudioSetText.kind(set.kind))
                    .font(.system(.footnote))
                    .foregroundStyle(ForgeColor.secondary)
                Spacer()
                Text(StudioSetText.reps(set))
                    .font(.system(.callout, weight: .medium))
                    .monospacedDigit()
                if let rir = set.rir {
                    Text(StudioSetText.reserve(rir, detailed: detailed))
                        .font(.system(.footnote))
                        .foregroundStyle(ForgeColor.secondary)
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).monospacedDigit().foregroundStyle(ForgeColor.secondary) }
    }
}

#endif
