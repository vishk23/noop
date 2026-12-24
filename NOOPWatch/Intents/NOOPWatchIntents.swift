import Foundation
import AppIntents
import StrandWatchLink
import StrandUtterance

// MARK: - Siri, Shortcuts and the Action button on the watch
//
// The intents run in the watch app's own process and log through the one link, exactly like a tap on the
// Log page (source "siri"): the entry counts at once on the wrist and waits in the outbox until the phone
// stores it. Values are checked by the same plausibility rule as every other entry. A free sentence is
// read by the offline reader and always confirmed before anything is stored.

enum WatchIntentError: Error, CustomLocalizedStringResourceConvertible {
    case implausible
    case unknownDrink
    case unknownStatus
    case nothingToLog

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .implausible: return "That value looks wrong, so nothing was logged."
        case .unknownDrink: return "Say a drink from your list or an amount in milligrams."
        case .unknownStatus: return "That status is not one of yours."
        case .nothingToLog: return "There was nothing to log."
        }
    }
}

@MainActor
private func logFromSiri(_ kind: WatchWrite.Kind) throws -> String {
    let link = WatchLink.shared
    guard link.log(kind, source: "siri") != nil else { throw WatchIntentError.implausible }
    return WatchLogText.describe(kind, bundle: link.bundle)
}

struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water"
    static let description = IntentDescription("Log water you drank, in millilitres.")
    static let openAppWhenRun = false

    @Parameter(title: "Amount (ml)", default: 250)
    var amount: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try logFromSiri(.hydration(ml: Double(amount)))
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(text).")))
    }
}

struct LogCaffeineIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Caffeine"
    static let description = IntentDescription("Log one of your drinks, or an amount of caffeine in milligrams.")
    static let openAppWhenRun = false

    @Parameter(title: "Drink")
    var drink: String?

    @Parameter(title: "Milligrams")
    var milligrams: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let bundle = WatchLink.shared.bundle
        var kind: WatchWrite.Kind?
        if let name = drink?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            // The reader knows the wearer's drinks and their synonyms in every language it reads.
            let parse = WatchVoice.parse(name, bundle: bundle)
            for intent in parse.intents {
                if case .caffeine(let id?, let mg, _) = intent {
                    kind = .caffeine(drinkId: id, mg: milligrams.map { Double($0) } ?? mg)
                    break
                }
            }
            if kind == nil, let d = bundle?.caffeine?.drinks.first(where: {
                $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            }) {
                kind = .caffeine(drinkId: d.id, mg: milligrams.map { Double($0) } ?? d.mg)
            }
        } else if let mg = milligrams {
            kind = .caffeine(drinkId: nil, mg: Double(mg))
        }
        guard let kind else { throw WatchIntentError.unknownDrink }
        let text = try logFromSiri(kind)
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(text).")))
    }
}

struct LogMoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Mood"
    static let description = IntentDescription("Log your mood from 1 (awful) to 5 (great).")
    static let openAppWhenRun = false

    @Parameter(title: "Mood (1 to 5)")
    var mood: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try logFromSiri(.mood(value: mood))
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(text).")))
    }
}

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Weight"
    static let description = IntentDescription("Log your body weight in your usual unit.")
    static let openAppWhenRun = false

    @Parameter(title: "Weight")
    var weight: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let pounds = WatchLogText.isPounds(WatchLink.shared.bundle)
        let kg = pounds ? weight / WatchLogText.poundsPerKg : weight
        let text = try logFromSiri(.weight(kg: kg))
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(text).")))
    }
}

struct SetStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Status"
    static let description = IntentDescription("Set today's status, such as sick or on a break.")
    static let openAppWhenRun = false

    @Parameter(title: "Status")
    var status: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let bundle = WatchLink.shared.bundle
        let options = bundle?.statusOptions ?? []
        var id = options.first { $0.name.localizedCaseInsensitiveCompare(status) == .orderedSame }?.id
        if id == nil {
            for intent in WatchVoice.parse(status, bundle: bundle).intents {
                if case .activityStatus(let found) = intent { id = found; break }
            }
        }
        guard let id else { throw WatchIntentError.unknownStatus }
        let text = try logFromSiri(.activityStatus(id: id))
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(text).")))
    }
}

/// "Log in NOOP Forge": a free sentence, read offline and confirmed before anything is stored. A
/// sentence the watch cannot read goes to the phone, whose reading comes back to the Log page as a card.
struct VoiceLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Log by Voice"
    static let description = IntentDescription("Say what you had or how you feel, for example \"500 ml water and an espresso\".")
    static let openAppWhenRun = false

    @Parameter(title: "Entry")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let link = WatchLink.shared
        let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { throw WatchIntentError.nothingToLog }
        let kinds = WatchVoice.kinds(of: WatchVoice.parse(sentence, bundle: link.bundle))
        if kinds.isEmpty {
            guard link.log(.rawUtterance(text: sentence, locale: WatchVoice.locale), source: "siri") != nil else {
                throw WatchIntentError.nothingToLog
            }
            return .result(dialog: IntentDialog(stringLiteral: String(
                localized: "Your iPhone will read this. Confirm it on the Log page of your watch.")))
        }
        let summary = kinds.map { WatchLogText.describe($0, bundle: link.bundle) }.joined(separator: ", ")
        // Throws when the wearer declines, so nothing below runs.
        try await requestConfirmation(
            result: .result(dialog: IntentDialog(stringLiteral: String(localized: "Save \(summary)?"))))
        let stored = kinds.filter { link.log($0, source: "siri") != nil }
        guard !stored.isEmpty else { throw WatchIntentError.implausible }
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Logged \(summary).")))
    }
}

struct NOOPWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartNOOPWorkoutIntent(),
                    phrases: ["Start a workout in \(.applicationName)", "Start training in \(.applicationName)"],
                    shortTitle: "Start Workout",
                    systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: VoiceLogIntent(),
                    phrases: ["Log in \(.applicationName)", "Add an entry in \(.applicationName)"],
                    shortTitle: "Log by Voice",
                    systemImageName: "waveform")
        AppShortcut(intent: LogWaterIntent(),
                    phrases: ["Log water in \(.applicationName)", "Add water in \(.applicationName)"],
                    shortTitle: "Log Water",
                    systemImageName: "drop.fill")
        AppShortcut(intent: LogCaffeineIntent(),
                    phrases: ["Log caffeine in \(.applicationName)", "Log a coffee in \(.applicationName)"],
                    shortTitle: "Log Caffeine",
                    systemImageName: "cup.and.saucer.fill")
        AppShortcut(intent: LogMoodIntent(),
                    phrases: ["Log my mood in \(.applicationName)"],
                    shortTitle: "Log Mood",
                    systemImageName: "face.smiling")
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["Log my weight in \(.applicationName)"],
                    shortTitle: "Log Weight",
                    systemImageName: "scalemass.fill")
        AppShortcut(intent: SetStatusIntent(),
                    phrases: ["Set my status in \(.applicationName)"],
                    shortTitle: "Set Status",
                    systemImageName: "figure.walk")
    }
}
