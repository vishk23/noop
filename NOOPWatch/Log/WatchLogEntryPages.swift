import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - The entry pages behind the Log grid
//
// Each page logs through the link (which counts the entry at once and holds it until the phone stores
// it), plays the success haptic and shows a short "Logged". Values the page shows (today's water and
// caffeine, the mood, the status) come from the link, so they include what was just entered.

// MARK: Water

struct WatchWaterLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var custom: Double = 250
    @State private var banner: String?

    private var presets: [Double] {
        let p = link.bundle?.hydration?.presetsMl.filter { $0 > 0 } ?? []
        return p.isEmpty ? [250, 330, 500] : Array(p.prefix(4))
    }

    private var goal: Double? { link.bundle?.hydration?.goalMl.flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        ScrollView {
            VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
                HStack(spacing: ForgeWatchPalette.Metrics.spacing) {
                    WatchRing(fraction: goal.map { link.hydrationMl / $0 }, color: ForgeWatchPalette.hydration,
                              lineWidth: ForgeWatchPalette.Metrics.ringLineSmall)
                        .frame(width: 40, height: 40)
                        .watchDimmable()
                    WatchMetricHero(label: String(localized: "Today"), value: WatchLogText.ml(link.hydrationMl),
                                    unit: goal.map { String(localized: "of \(WatchLogText.ml($0)) ml") } ?? "ml",
                                    color: ForgeWatchPalette.hydration, placeholder: "–")
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                          spacing: ForgeWatchPalette.Metrics.spacing) {
                    ForEach(presets, id: \.self) { ml in
                        Button {
                            add(ml, source: "tap")
                        } label: {
                            Text("+\(WatchLogText.ml(ml)) ml")
                                .font(ForgeWatchPalette.Font.value)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.watchAction(ForgeWatchPalette.hydration))
                    }
                }
                WatchCrownStepper(value: $custom, range: 50...2000, step: 50, color: ForgeWatchPalette.hydration) {
                    String(localized: "\(WatchLogText.ml($0)) ml")
                }
                Button {
                    add(custom, source: "crown")
                } label: {
                    Label("Add", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.watchAction(ForgeWatchPalette.hydration))
                WatchLinkStatusLine()
            }
            .scenePadding(.horizontal)
        }
        .navigationTitle("Water")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
    }

    private func add(_ ml: Double, source: String) {
        if link.logWithFeedback(.hydration(ml: ml), source: source) {
            banner = String(localized: "\(WatchLogText.ml(ml)) ml logged")
        }
    }
}

// MARK: Caffeine

struct WatchCaffeineLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var customMg: Double = 80
    @State private var banner: String?

    private var drinks: [WatchStateBundle.CaffeineDrink] { link.bundle?.caffeine?.drinks ?? [] }

    var body: some View {
        List {
            Section {
                WatchMetricHero(label: String(localized: "Today"), value: WatchLogText.mg(link.caffeineMg),
                                unit: "mg", color: ForgeWatchPalette.caffeine, placeholder: "–")
                    .listRowBackground(Color.clear)
            }
            Section {
                if drinks.isEmpty {
                    Text("Your drinks come from your iPhone.")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                }
                ForEach(drinks) { drink in
                    Button {
                        if link.logWithFeedback(.caffeine(drinkId: drink.id, mg: drink.mg), source: "tap") {
                            banner = String(localized: "\(drink.name) logged")
                        }
                    } label: {
                        HStack {
                            Image(systemName: drink.symbol.isEmpty ? "cup.and.saucer.fill" : drink.symbol)
                                .foregroundStyle(ForgeWatchPalette.caffeine)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(drink.name)
                                    .font(ForgeWatchPalette.Font.label)
                                    .foregroundStyle(ForgeWatchPalette.primaryText)
                                Text("\(WatchLogText.mg(drink.mg)) mg")
                                    .font(ForgeWatchPalette.Font.caption)
                                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                            }
                        }
                    }
                }
            }
            Section("Custom") {
                WatchCrownStepper(value: $customMg, range: 10...400, step: 10, color: ForgeWatchPalette.caffeine) {
                    String(localized: "\(WatchLogText.mg($0)) mg")
                }
                Button {
                    if link.logWithFeedback(.caffeine(drinkId: nil, mg: customMg), source: "crown") {
                        banner = String(localized: "\(WatchLogText.mg(customMg)) mg logged")
                    }
                } label: {
                    Label("Add", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.watchAction(ForgeWatchPalette.caffeine))
            }
            WatchLinkStatusLine().listRowBackground(Color.clear)
        }
        .navigationTitle("Caffeine")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
    }
}

// MARK: Mood

struct WatchMoodLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var banner: String?

    /// 1 (awful) ... 5 (great).
    static let faces = ["😣", "🙁", "😐", "🙂", "😄"]

    static func word(_ value: Int) -> String {
        switch value {
        case 1: return String(localized: "Awful")
        case 2: return String(localized: "Low")
        case 3: return String(localized: "Okay")
        case 4: return String(localized: "Good")
        default: return String(localized: "Great")
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
                Text(link.mood.map { Self.word($0) } ?? String(localized: "How do you feel?"))
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.mood)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 6) {
                    ForEach(1...5, id: \.self) { value in
                        Button {
                            if link.logWithFeedback(.mood(value: value), source: "tap") {
                                banner = String(localized: "Mood logged")
                            }
                        } label: {
                            Text(verbatim: Self.faces[value - 1])
                                .font(ForgeWatchPalette.Font.large)
                                .frame(width: 48, height: 48)
                                .background(link.mood == value ? ForgeWatchPalette.mood.opacity(0.35)
                                                                : ForgeWatchPalette.tile,
                                            in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(Self.word(value)))
                    }
                }
                WatchLinkStatusLine()
            }
            .scenePadding(.horizontal)
        }
        .navigationTitle("Mood")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
    }
}

// MARK: Status

struct WatchStatusLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var banner: String?

    var body: some View {
        List {
            let options = link.bundle?.statusOptions ?? []
            if options.isEmpty {
                Text("Statuses come from your iPhone.")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
            ForEach(options) { option in
                Button {
                    if link.logWithFeedback(.activityStatus(id: option.id), source: "tap") {
                        banner = String(localized: "Status set")
                    }
                } label: {
                    HStack {
                        Image(systemName: option.symbol.isEmpty ? "circle" : option.symbol)
                            .foregroundStyle(ForgeWatchPalette.training)
                        Text(option.name)
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(ForgeWatchPalette.primaryText)
                        Spacer()
                        if link.activityStatusId == option.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(ForgeWatchPalette.training)
                                .accessibilityLabel(Text("Current"))
                        }
                    }
                }
            }
            WatchLinkStatusLine().listRowBackground(Color.clear)
        }
        .navigationTitle("Status")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
    }
}

// MARK: Journal

struct WatchJournalLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var banner: String?
    /// Answers given here this visit, until the phone's bundle carries them.
    @State private var answered: [String: Bool] = [:]

    var body: some View {
        List {
            let questions = link.bundle?.journal ?? []
            if questions.isEmpty {
                Text("Journal questions come from your iPhone.")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
            ForEach(questions) { q in
                if q.style == "numeric" {
                    NavigationLink {
                        WatchJournalValuePage(question: q)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(q.text)
                                .font(ForgeWatchPalette.Font.label)
                                .foregroundStyle(ForgeWatchPalette.primaryText)
                            if let v = q.value {
                                Text(WatchLogText.oneDecimal(v))
                                    .font(ForgeWatchPalette.Font.caption)
                                    .foregroundStyle(ForgeWatchPalette.journal)
                            }
                        }
                    }
                } else {
                    yesNoRow(q)
                }
            }
            WatchLinkStatusLine().listRowBackground(Color.clear)
        }
        .navigationTitle("Journal")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
    }

    private func yesNoRow(_ q: WatchStateBundle.JournalQuestion) -> some View {
        let current = answered[q.id] ?? q.answeredYes
        return VStack(alignment: .leading, spacing: 6) {
            Text(q.text)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                answerButton(q, yes: true, selected: current == true)
                answerButton(q, yes: false, selected: current == false)
            }
        }
        .padding(.vertical, 4)
    }

    private func answerButton(_ q: WatchStateBundle.JournalQuestion, yes: Bool, selected: Bool) -> some View {
        Button {
            if link.logWithFeedback(.journal(questionId: q.id, yes: yes, value: nil), source: "tap") {
                answered[q.id] = yes
                banner = String(localized: "Answer saved")
            }
        } label: {
            Text(yes ? String(localized: "Yes") : String(localized: "No"))
                .font(ForgeWatchPalette.Font.label)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(selected ? ForgeWatchPalette.journal : ForgeWatchPalette.secondaryText)
    }
}

/// A numeric journal answer, picked with the crown.
struct WatchJournalValuePage: View {
    let question: WatchStateBundle.JournalQuestion
    @Environment(WatchLink.self) private var link
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double

    init(question: WatchStateBundle.JournalQuestion) {
        self.question = question
        _value = State(initialValue: question.value ?? 0)
    }

    var body: some View {
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            Text(question.text)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            WatchCrownStepper(value: $value, range: 0...1000, step: 1, color: ForgeWatchPalette.journal) {
                WatchLogText.oneDecimal($0)
            }
            Button {
                if link.logWithFeedback(.journal(questionId: question.id, yes: nil, value: value), source: "crown") {
                    dismiss()
                }
            } label: {
                Label("Save", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.watchAction(ForgeWatchPalette.journal))
        }
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
    }
}

// MARK: Weight

struct WatchWeightLogPage: View {
    @Environment(WatchLink.self) private var link
    @State private var value: Double = 0
    @State private var started = false
    @State private var banner: String?

    private var pounds: Bool { WatchLogText.isPounds(link.bundle) }
    private var range: ClosedRange<Double> { pounds ? 66...660 : 30...300 }
    private var unit: String { pounds ? "lb" : "kg" }

    var body: some View {
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            if let kg = link.bundle?.profile?.latestWeightKg {
                Text("Last: \(WatchLogText.weight(kg: kg, bundle: link.bundle))")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .watchDimmable()
            }
            WatchCrownStepper(value: $value, range: range, step: 0.1, color: ForgeWatchPalette.weight) {
                "\(WatchLogText.oneDecimal($0)) \(unit)"
            }
            Button {
                let kg = pounds ? value / WatchLogText.poundsPerKg : value
                if link.logWithFeedback(.weight(kg: kg), source: "crown") {
                    banner = String(localized: "Weight logged")
                }
            } label: {
                Label("Save", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.watchAction(ForgeWatchPalette.weight))
            WatchLinkStatusLine()
        }
        .navigationTitle("Weight")
        .containerBackground(ForgeWatchPalette.canvas, for: .navigation)
        .watchLogBanner($banner)
        .onAppear {
            guard !started else { return }
            started = true
            // Start from the last weight the phone knows, in the wearer's unit; otherwise a middle value.
            let kg = link.bundle?.profile?.latestWeightKg ?? 75
            let start = pounds ? kg * WatchLogText.poundsPerKg : kg
            value = min(range.upperBound, max(range.lowerBound, (start * 10).rounded() / 10))
        }
    }
}
