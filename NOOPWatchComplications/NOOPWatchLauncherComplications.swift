import WidgetKit
import SwiftUI
import AppIntents
import StrandDesign
import StrandWatchLink

// MARK: - Launchers on the face and in Control Center
//
// Complications that start something rather than show a score, as Apple's Workout and Mindfulness
// complications do: start a workout, breathe, log. Each tap lands on its page through `WatchDeepLink`.
// The same three are offered as Control Center controls on watchOS 26, where they can also sit on the
// Action button; those run the open-page intents shared with the app (NOOPWatch/Intents).

/// What a launcher starts.
enum ComplicationLauncher: String, AppEnum, CaseIterable {
    case workout, breathe, log

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shortcut"
    static let caseDisplayRepresentations: [ComplicationLauncher: DisplayRepresentation] = [
        .workout: "Start workout", .breathe: "Breathe", .log: "Log",
    ]

    var resource: LocalizedStringResource {
        switch self {
        case .workout: return "Start workout"
        case .breathe: return "Breathe"
        case .log: return "Log"
        }
    }

    var title: String { String(localized: resource) }

    var symbol: String {
        switch self {
        case .workout: return "figure.run"
        case .breathe: return "wind"
        case .log: return "plus"
        }
    }

    var color: Color {
        switch self {
        case .workout: return ForgeWatchPalette.training
        case .breathe: return ForgeWatchPalette.breathe
        case .log: return ForgeWatchPalette.hydration
        }
    }

    var link: WatchDeepLink {
        switch self {
        case .workout: return .workouts
        case .breathe: return .breathe(start: true)
        case .log: return .log
        }
    }
}

// MARK: The view

/// One launcher in every family: a lit disc with the symbol, and in the rectangular card a line of
/// context (the planned session, water so far).
struct NOOPLauncherView: View {
    @Environment(\.widgetFamily) private var family
    let launcher: ComplicationLauncher
    let entry: NOOPEntry

    var body: some View {
        content
            .widgetURL(launcher.link.url)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(launcher.title)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            Label(launcher.title, systemImage: launcher.symbol)
        case .accessoryRectangular:
            rectangular
        #if os(watchOS)
        case .accessoryCorner:
            Image(systemName: launcher.symbol)
                .font(ForgeWatchPalette.Font.value)
                .foregroundStyle(launcher.color)
                .widgetAccentable()
                .widgetLabel { Text(launcher.title) }
        #endif
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: launcher.symbol)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(launcher.color)
                    .widgetAccentable()
            }
        }
    }

    private var rectangular: some View {
        HStack(spacing: 8) {
            Image(systemName: launcher.symbol)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(ForgeWatchPalette.canvas)
                .frame(width: 36, height: 36)
                .background(launcher.color, in: Circle())
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(launcher.title)
                    .font(ForgeWatchPalette.Font.title)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .lineLimit(1)
                Text(detail)
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    /// The line under the name: what this tap is for right now.
    private var detail: String {
        let data = entry.data
        let date = entry.date
        switch launcher {
        case .workout:
            if let s = data.nextSession(at: date) {
                if let at = s.at { return "\(s.title) · \(ComplicationFormat.time(at))" }
                return s.title
            }
            return String(localized: "Run, ride, walk or lift")
        case .breathe:
            return String(localized: "A calm minute, guided by taps")
        case .log:
            if data.hasWater {
                return String(localized: "Water \(ComplicationFormat.litres(data.waterMl(at: date))) today")
            }
            return String(localized: "Water, caffeine, mood or by voice")
        }
    }
}

// MARK: Configuration

struct SelectLauncherIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a shortcut"
    static let description = IntentDescription("Pick what this complication starts.")

    @Parameter(title: "Shortcut", default: .workout)
    var launcher: ComplicationLauncher

    init() {}

    init(launcher: ComplicationLauncher) {
        self.launcher = launcher
    }
}

struct NOOPLauncherEntry: TimelineEntry {
    let date: Date
    let launcher: ComplicationLauncher
    let entry: NOOPEntry
}

struct NOOPLauncherProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NOOPLauncherEntry {
        NOOPLauncherEntry(date: Date(), launcher: .workout, entry: NOOPEntry(date: Date(), data: .preview))
    }

    func snapshot(for configuration: SelectLauncherIntent, in context: Context) async -> NOOPLauncherEntry {
        let data: ComplicationData = context.isPreview ? .preview : .load()
        return NOOPLauncherEntry(date: Date(), launcher: configuration.launcher, entry: NOOPEntry(date: Date(), data: data))
    }

    func timeline(for configuration: SelectLauncherIntent, in context: Context) async -> Timeline<NOOPLauncherEntry> {
        // The detail line follows the same day boundaries as the metrics.
        let base = NOOPTimeline.standard(data: .load())
        return Timeline(entries: base.entries.map {
            NOOPLauncherEntry(date: $0.date, launcher: configuration.launcher, entry: $0)
        }, policy: base.policy)
    }

    #if os(watchOS)
    /// Each shortcut is its own ready-made complication in the face editor.
    func recommendations() -> [AppIntentRecommendation<SelectLauncherIntent>] {
        ComplicationLauncher.allCases.map {
            AppIntentRecommendation(intent: SelectLauncherIntent(launcher: $0), description: $0.resource)
        }
    }
    #endif
}

struct NOOPLauncherComplication: Widget {
    let kind = "NOOPLauncherComplication"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectLauncherIntent.self, provider: NOOPLauncherProvider()) { item in
            NOOPLauncherView(launcher: item.launcher, entry: item.entry)
                .containerBackground(ForgeWatchPalette.canvas, for: .widget)
        }
        .configurationDisplayName("NOOP Shortcut")
        .description("Start a workout, breathe or log from the watch face.")
        .supportedFamilies(NOOPFamilies.all)
    }
}

// MARK: - Control Center (watchOS 26)

/// One control per launcher, built the same way.
@available(watchOS 26.0, *)
enum NOOPLauncherControl {
    static func configuration<I: AppIntent>(_ launcher: ComplicationLauncher, intent: I,
                                            kind: String) -> some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: intent) {
                Label(launcher.title, systemImage: launcher.symbol)
            }
            .tint(launcher.color)
        }
        .displayName(launcher.resource)
    }
}

@available(watchOS 26.0, *)
struct NOOPWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        NOOPLauncherControl.configuration(.workout, intent: OpenNOOPWorkoutsIntent(), kind: "NOOPWorkoutControl")
    }
}

@available(watchOS 26.0, *)
struct NOOPBreatheControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        NOOPLauncherControl.configuration(.breathe, intent: OpenNOOPBreatheIntent(), kind: "NOOPBreatheControl")
    }
}

@available(watchOS 26.0, *)
struct NOOPLogControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        NOOPLauncherControl.configuration(.log, intent: OpenNOOPLogIntent(), kind: "NOOPLogControl")
    }
}
