import SwiftUI
import StrandDesign
import StrandWatchLink
import StrandUtterance

// MARK: - Shared pieces of the Log page, the voice entry and the App Intents
//
// One mapping from what the sentence reader understood to what the link stores, one way to describe an
// entry in words (the voice confirm card, the phone's proposals and Siri's answers all read the same
// sentence for the same entry), and the reader's context built from the phone's bundle.

enum WatchLogText {
    static func ml(_ v: Double) -> String { Int(v.rounded()).formatted() }
    static func mg(_ v: Double) -> String { Int(v.rounded()).formatted() }
    static func oneDecimal(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }

    static func isPounds(_ bundle: WatchStateBundle?) -> Bool {
        (bundle?.profile?.weightUnit ?? "kg").lowercased().hasPrefix("lb")
    }

    static let poundsPerKg = 1 / 0.45359237

    /// A body weight in the wearer's unit, with the unit.
    static func weight(kg: Double, bundle: WatchStateBundle?) -> String {
        isPounds(bundle)
            ? String(localized: "\(oneDecimal(kg * poundsPerKg)) lb")
            : String(localized: "\(oneDecimal(kg)) kg")
    }

    /// One entry in a short sentence, with the wearer's own names from the bundle.
    static func describe(_ kind: WatchWrite.Kind, bundle: WatchStateBundle?) -> String {
        switch kind {
        case .hydration(let ml):
            return String(localized: "\(self.ml(ml)) ml water")
        case .caffeine(let drinkId, let mg):
            if let name = bundle?.caffeine?.drinks.first(where: { $0.id == drinkId })?.name {
                return String(localized: "\(name), \(self.mg(mg)) mg caffeine")
            }
            return String(localized: "\(self.mg(mg)) mg caffeine")
        case .mood(let value):
            return String(localized: "Mood \(value) of 5")
        case .journal(let id, let yes, let value):
            let question = bundle?.journal.first(where: { $0.id == id })?.text ?? id
            if let yes {
                return yes ? String(localized: "\(question) Yes") : String(localized: "\(question) No")
            }
            return String(localized: "\(question) \(oneDecimal(value ?? 0))")
        case .activityStatus(let id):
            let name = bundle?.statusOptions.first(where: { $0.id == id })?.name ?? id
            return String(localized: "Status: \(name)")
        case .weight(let kg):
            return String(localized: "Weight \(weight(kg: kg, bundle: bundle))")
        case .breath(_, let seconds, _):
            return String(localized: "Breathing, \(Int((seconds / 60).rounded())) min")
        case .rawUtterance(let text, _):
            return text
        case .sportList(let ids):
            return String(localized: "Workout list, \(ids.count) sports")
        }
    }

    static func symbol(_ kind: WatchWrite.Kind) -> String {
        switch kind {
        case .hydration: return "drop.fill"
        case .caffeine: return "cup.and.saucer.fill"
        case .mood: return "face.smiling"
        case .journal: return "book.closed.fill"
        case .activityStatus: return "figure.walk"
        case .weight: return "scalemass.fill"
        case .breath: return "wind"
        case .rawUtterance: return "waveform"
        case .sportList: return "list.bullet"
        }
    }

    static func color(_ kind: WatchWrite.Kind) -> Color {
        switch kind {
        case .hydration: return ForgeWatchPalette.hydration
        case .caffeine: return ForgeWatchPalette.caffeine
        case .mood: return ForgeWatchPalette.mood
        case .journal: return ForgeWatchPalette.journal
        case .activityStatus: return ForgeWatchPalette.training
        case .weight: return ForgeWatchPalette.weight
        case .breath: return ForgeWatchPalette.breathe
        case .rawUtterance, .sportList: return ForgeWatchPalette.secondaryText
        }
    }
}

enum WatchVoice {
    /// The reader's context from the phone's bundle: the wearer's drinks, yes/no journal questions,
    /// statuses and weight unit. The reader adds its own synonyms in every language it knows.
    static func context(bundle: WatchStateBundle?, inWorkout: Bool = false) -> UtteranceContext {
        UtteranceContext(
            drinks: (bundle?.caffeine?.drinks ?? []).map { .init(id: $0.id, names: [$0.name], mg: $0.mg) },
            journalQuestions: (bundle?.journal ?? []).filter { $0.style == "yesNo" }
                .map { .init(id: $0.id, names: [$0.text]) },
            statuses: (bundle?.statusOptions ?? []).map { .init(id: $0.id, names: [$0.name]) },
            weightUnit: isLb(bundle) ? "lb" : "kg",
            inWorkout: inWorkout)
    }

    private static func isLb(_ bundle: WatchStateBundle?) -> Bool { WatchLogText.isPounds(bundle) }

    /// The locale the sentence was spoken in: dictation follows the watch's language.
    static var locale: String { Locale.current.identifier }

    static func parse(_ text: String, bundle: WatchStateBundle?) -> UtteranceParse {
        UtteranceParser.parse(text, locale: locale, context: context(bundle: bundle))
    }

    /// What the link stores for an understood entry; nil for workout-only readings (sets, rest), which
    /// the Log page does not store.
    static func kind(for intent: UtteranceIntent) -> WatchWrite.Kind? {
        switch intent {
        case .hydration(let ml): return .hydration(ml: ml)
        case .caffeine(let drinkId, let mg, _): return .caffeine(drinkId: drinkId, mg: mg)
        case .mood(let v): return .mood(value: v)
        case .journal(let id, let yes): return .journal(questionId: id, yes: yes, value: nil)
        case .activityStatus(let id): return .activityStatus(id: id)
        case .weight(let kg): return .weight(kg: kg)
        case .strengthSets, .rest: return nil
        }
    }

    /// The storable entries of a reading, in the order they were said.
    static func kinds(of parse: UtteranceParse) -> [WatchWrite.Kind] {
        parse.isUsable ? parse.intents.compactMap(kind(for:)) : []
    }
}

/// A sentence the wearer spoke and its reading, waiting on the confirm card.
struct WatchVoiceReading: Identifiable {
    let id = UUID()
    let text: String
    let kinds: [WatchWrite.Kind]
}

// MARK: - Logging with feedback

extension WatchLink {
    /// Logs an entry with the haptic for its outcome; false when the entry was refused as implausible.
    @discardableResult
    func logWithFeedback(_ kind: WatchWrite.Kind, source: String) -> Bool {
        let ok = log(kind, source: source) != nil
        (ok ? StrandHaptic.success : StrandHaptic.warning).play()
        return ok
    }
}

/// A short confirmation over an entry page ("Logged"), cleared after a moment.
struct WatchLogBanner: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(ForgeWatchPalette.Font.label)
                        .foregroundStyle(ForgeWatchPalette.primaryText)
                        .padding(.horizontal, ForgeWatchPalette.Metrics.tilePadding)
                        .padding(.vertical, 6)
                        .background(ForgeWatchPalette.tileRaised, in: Capsule())
                        .transition(.opacity)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: message)
            .task(id: message) {
                guard message != nil else { return }
                try? await Task.sleep(for: .seconds(1.6))
                message = nil
            }
    }
}

extension View {
    func watchLogBanner(_ message: Binding<String?>) -> some View { modifier(WatchLogBanner(message: message)) }
}

/// "Waiting for iPhone" and the phone's refusal, shown on every log page.
struct WatchLinkStatusLine: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        VStack(spacing: 4) {
            if let rejection = link.lastRejection {
                Button {
                    link.clearRejection()
                } label: {
                    Label(rejectionText(rejection.reason), systemImage: "exclamationmark.triangle.fill")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.caution)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Dismiss"))
            }
            if link.isWaitingForPhone {
                Label("Waiting for iPhone", systemImage: "iphone.radiowaves.left.and.right")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .watchDimmable()
            }
        }
    }

    private func rejectionText(_ reason: String) -> String {
        switch reason {
        case "implausible": return String(localized: "iPhone did not save an entry: the value looks wrong.")
        case "duplicateDay": return String(localized: "iPhone did not save an entry: that day already has one.")
        default: return String(localized: "iPhone did not save an entry.")
        }
    }
}
