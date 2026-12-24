import Foundation

/// The onboarding's packages and tiles for Android (`onboarding.packages`, `onboarding.tiles`): the same ones, in the
/// same words, as the iOS priorities and tiles steps (`OnboardingPackage`). The picks are stored here too, under the
/// iOS key, so whatever reads them later reads one value.
///
/// Analysis migration required: no. Which tiles are placed, nothing derived.
enum CoreOnboarding {
    struct Package: Encodable { let id: String, title: String, blurb: String, symbol: String, color: String }
    struct Tile: Encodable {
        let id: String, title: String, sentence: String, kind: String
        let key: String?, source: String?
        let symbol: String, color: String
    }
    struct Packages: Encodable { let packages: [Package]; let maxPicked: Int; let labels: [String: String] }
    struct Tiles: Encodable { let tiles: [Tile] }

    static func packages() -> Packages {
        Packages(packages: OnboardingPackage.allCases.map {
            Package(id: $0.rawValue, title: $0.title, blurb: $0.blurb, symbol: $0.symbol, color: $0.colorRole)
        }, maxPicked: OnboardingPackage.maxPicked, labels: labels)
    }

    /// The onboarding pages' words, from the iOS catalogue, so the Android steps write no copy of their own.
    static var labels: [String: String] {
        ["prioritiesTitle": String(localized: "What matters to you?"),
         "prioritiesSubtitle": String(localized: "Pick up to three, the most important first. Today is set up around them, and everything can be changed later."),
         "tilesTitle": String(localized: "Your Today"),
         "tilesSubtitle": String(localized: "These tiles fit what you picked. Keep the ones you want. Later you hold any tile on Today to move, resize or remove it."),
         "backupTitle": String(localized: "Keep a backup"),
         "backupSubtitle": String(localized: "NOOP keeps everything on this phone and nowhere else. A backup folder makes sure a lost or new phone does not mean lost data."),
         "backupCardTitle": String(localized: "A folder you choose"),
         "backupCardMessage": String(localized: "A cloud folder or one on this phone. NOOP writes a backup there each day and keeps the last few."),
         "backupChoose": String(localized: "Choose a backup folder"),
         "backupLater": String(localized: "You can also do this later in Settings under Data & Backup."),
         "memoryTitle": String(localized: "Give the coach a memory"),
         "memorySubtitle": String(localized: "With its memory model the coach finds what you wrote before, even in other words. It runs on this phone only."),
         "memoryCardTitle": String(localized: "A download of its own"),
         "memoryCardMessage": String(localized: "About 330 MB, once. Updates of NOOP keep it."),
         "memoryLater": String(localized: "You can also do this later in the coach's settings under Memory."),
         "whoopWarning": String(localized: "Keep the strap away from the official WHOOP app. It can install firmware that locks the strap for NOOP."),
         "soundOff": String(localized: "Sound off"),
         "sound": String(localized: "Calm sound"),
         "soundIsOn": String(localized: "Calm sound is on"),
         "withSound": String(localized: "With a calm sound")]
    }

    /// "Your heart right now: … beats a minute." for the bonded step.
    static func heartLine(_ bpm: Int) -> String { String(localized: "Your heart right now: \(bpm) beats a minute.") }

    /// The tiles the ranked picks propose; saving the picks on the way.
    static func tiles(picked ids: [String], save: Bool) -> Tiles {
        let picked = ids.compactMap(OnboardingPackage.init(rawValue:))
        if save { OnboardingPriorities.save(picked) }
        return Tiles(tiles: OnboardingPackage.tiles(for: picked).map {
            Tile(id: $0.rawValue, title: $0.title, sentence: $0.sentence, kind: $0.widgetKind,
                 key: $0.measureKey, source: $0.measureSource, symbol: $0.symbol, color: $0.colorRole)
        })
    }

    struct Look: Encodable { let id: String, title: String, blurb: String, symbol: String, color: String; let settings: [ForgeLook.Setting] }

    /// The four looks and the settings each writes (`looks.list`); Android writes them into its own settings.
    static func looks() -> [String: [Look]] {
        ["looks": ForgeLook.allCases.map { Look(id: $0.rawValue, title: $0.title, blurb: $0.blurb, symbol: $0.symbol, color: $0.colorRole,
                                                settings: $0.settings) }]
    }
}
