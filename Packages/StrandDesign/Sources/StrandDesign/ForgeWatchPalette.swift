import SwiftUI

/// The Forge design on the wrist: true black for the OLED, the data in colour, nothing else. Watch views
/// and complications take every colour, size and corner from here, so the two never drift apart and no
/// watch file carries a literal.
///
/// The score colours are the phone's own tokens (`StrandPalette`), so a ring on the wrist matches the
/// ring on the phone; only the chrome is the watch's (pure black canvas, Apple's dark tile grey).
public enum ForgeWatchPalette {
    // MARK: Chrome
    /// True black: lit pixels only where there is data.
    public static let canvas = Color.black
    /// The tile behind grouped content, Apple's dark secondary background.
    public static let tile = Color(hex: "#1C1C1E")
    /// A pressed or selected tile.
    public static let tileRaised = Color(hex: "#2C2C2E")
    /// The empty part of a ring or gauge.
    public static let track = Color(hex: "#FFFFFF26")
    public static let hairline = Color(hex: "#FFFFFF1F")
    public static let primaryText = Color.white
    public static let secondaryText = Color(hex: "#EBEBF5B8")
    public static let tertiaryText = Color(hex: "#EBEBF594")

    // MARK: Data
    public static var charge: Color { StrandPalette.chargeColor }
    public static func charge(_ score: Double) -> Color { StrandPalette.chargeRingColor(score) }
    /// The Forge Effort orange the watch has drawn since the redesign.
    public static let effort = Color(hex: "#FF8A3D")
    /// The Forge Rest violet.
    public static let rest = Color(hex: "#A996FF")
    public static var stress: Color { StrandPalette.stressColor }
    public static let heart = Color(hex: "#FF375F")
    public static let hydration = Color(hex: "#32ADE6")
    public static let caffeine = Color(hex: "#C08A5B")
    public static let mood = Color(hex: "#FFD60A")
    public static let weight = Color(hex: "#64D2FF")
    public static let journal = Color(hex: "#BF5AF2")
    public static let breathe = Color(hex: "#5AC8FA")
    public static let training = Color(hex: "#A3E635")
    public static let positive = Color(hex: "#30D158")
    public static let caution = Color(hex: "#FFD60A")
    public static let negative = Color(hex: "#FF453A")
    public static var sleepAwake: Color { StrandPalette.sleepAwake }
    public static var sleepLight: Color { StrandPalette.sleepLight }
    public static var sleepDeep: Color { StrandPalette.sleepDeep }
    public static var sleepREM: Color { StrandPalette.sleepREM }

    /// The heart-rate zone colour (1...5), the phone's own zone tokens.
    public static func zone(_ index: Int) -> Color {
        switch index {
        case ...1: return StrandPalette.zone1
        case 2: return StrandPalette.zone2
        case 3: return StrandPalette.zone3
        case 4: return StrandPalette.zone4
        default: return StrandPalette.zone5
        }
    }

    /// A sleep stage key ("awake", "light", "deep", "rem") to its colour.
    public static func sleepStage(_ key: String) -> Color {
        switch key {
        case "deep": return sleepDeep
        case "rem": return sleepREM
        case "awake": return sleepAwake
        default: return sleepLight
        }
    }

    // MARK: Metrics
    public enum Metrics {
        public static let tileCorner: CGFloat = 14
        public static let tilePadding: CGFloat = 10
        public static let spacing: CGFloat = 8
        public static let ringLine: CGFloat = 7
        public static let ringLineSmall: CGFloat = 4
        /// Dimmed (Always On) content opacity.
        public static let dimmedOpacity: Double = 0.55
        /// The height of a watch action button. The system `.borderedProminent` runs past 50 pt on an
        /// Ultra and leaves the number it acts on the smaller thing on screen.
        public static let actionHeight: CGFloat = 38
        /// The gap between two stacked action buttons, so a thumb aimed at one never lands on the other.
        public static let actionGap: CGFloat = 12
    }

    // MARK: Type (SF Rounded, as Apple's fitness apps)
    public enum Font {
        public static let hero = SwiftUI.Font.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit()
        public static let large = SwiftUI.Font.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit()
        public static let value = SwiftUI.Font.system(.title3, design: .rounded).weight(.semibold).monospacedDigit()
        /// A short line of text that is the point of a card ("500 ml water"): bolder than a label, well
        /// below a value, so two entries fit without wrapping.
        public static let title = SwiftUI.Font.system(.headline, design: .rounded).weight(.semibold)
        public static let label = SwiftUI.Font.system(.footnote, design: .rounded).weight(.medium)
        public static let caption = SwiftUI.Font.system(.caption2, design: .rounded)
        /// The tiny marker inside a complication ("cal" under a calibrating score).
        public static let complicationCaption = SwiftUI.Font.system(size: 8, weight: .semibold, design: .rounded)
        public static let unit = SwiftUI.Font.system(.footnote, design: .rounded).weight(.semibold)
        /// The name in capitals under a score ring on Today; the compact size when one of the three names
        /// is long ("ANSTRENGUNG"), so all three keep one size.
        public static let ringLabel = SwiftUI.Font.system(size: 11, weight: .semibold, design: .rounded)
        public static let ringLabelCompact = SwiftUI.Font.system(size: 9, weight: .semibold, design: .rounded)
    }
}

// MARK: - Components

/// A ring that fills to `fraction` over the watch track; nil draws the empty track only (a score still
/// calibrating is never drawn as a number or a fill).
public struct WatchRing: View {
    public var fraction: Double?
    public var color: Color
    public var lineWidth: CGFloat

    public init(fraction: Double?, color: Color, lineWidth: CGFloat = ForgeWatchPalette.Metrics.ringLine) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(ForgeWatchPalette.track, lineWidth: lineWidth)
            if let fraction {
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: max(0.001, min(1, fraction)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A countdown dial: a ring as large as the space allows, with its content sized from the ring itself,
/// so the number always sits inside the ring with air around it, from a 41 mm case to an Ultra. The
/// content gets the ring's diameter to size its type by.
public struct WatchDial<Content: View>: View {
    public var fraction: Double?
    public var color: Color
    /// The empty part of the ring; nil for the watch track.
    public var trackColor: Color?
    @ViewBuilder public var content: (_ diameter: CGFloat) -> Content

    public init(fraction: Double?, color: Color, trackColor: Color? = nil,
                @ViewBuilder content: @escaping (_ diameter: CGFloat) -> Content) {
        self.fraction = fraction
        self.color = color
        self.trackColor = trackColor
        self.content = content
    }

    public var body: some View {
        GeometryReader { geo in
            let diameter = min(geo.size.width, geo.size.height)
            let line = max(6, min(10, diameter * 0.065))
            ZStack {
                Circle().inset(by: line / 2).stroke(trackColor ?? ForgeWatchPalette.track, lineWidth: line)
                if let fraction {
                    Circle()
                        .inset(by: line / 2)
                        .trim(from: 0, to: max(0.001, min(1, fraction)))
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                // The widest text that fits inside the ring with a margin: the chord at the text's height.
                content(diameter)
                    .frame(width: diameter * 0.66)
            }
            .frame(width: diameter, height: diameter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

public extension ForgeWatchPalette.Font {
    /// The countdown inside a `WatchDial`, sized from its diameter.
    static func dial(_ diameter: CGFloat) -> SwiftUI.Font {
        .system(size: max(24, diameter * 0.27), weight: .semibold, design: .rounded).monospacedDigit()
    }
}

/// The big number of a detail page: value, unit and a short label, or "needs more data" without a value.
public struct WatchMetricHero: View {
    /// What the number is ("now", "today"), drawn under it in the data colour; nil when the page title
    /// already names it. Never above the number: the page title is the only heading.
    public var label: String?
    public var value: String?
    public var unit: String?
    public var color: Color
    public var placeholder: String

    public init(label: String?, value: String?, unit: String? = nil, color: Color, placeholder: String) {
        self.label = label
        self.value = value
        self.unit = unit
        self.color = color
        self.placeholder = placeholder
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let value {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(ForgeWatchPalette.Font.hero)
                        .foregroundStyle(ForgeWatchPalette.primaryText)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let unit {
                        Text(unit)
                            .font(ForgeWatchPalette.Font.unit)
                            .foregroundStyle(ForgeWatchPalette.secondaryText)
                    }
                }
            } else {
                Text(placeholder)
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let label {
                Text(label)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(color)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A grouped tile on the black canvas: symbol and title in the data colour, the value below.
public struct WatchTile<Content: View>: View {
    public var title: String
    public var symbol: String
    public var color: Color
    @ViewBuilder public var content: () -> Content

    public init(title: String, symbol: String, color: Color, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(color)
                .lineLimit(1)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile, in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner,
                                                                 style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A confirmation card: what was understood, and the two answers. Used for every voice entry before it is
/// stored, and for destructive choices in a workout.
public struct WatchConfirmCard: View {
    public var title: String
    public var detail: String
    public var symbol: String
    public var color: Color
    public var confirmTitle: String
    public var cancelTitle: String
    public var onConfirm: () -> Void
    public var onCancel: () -> Void

    public init(title: String, detail: String, symbol: String, color: Color, confirmTitle: String,
                cancelTitle: String, onConfirm: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
            // One line per entry ("500 ml water", "Espresso, 63 mg caffeine"), so two entries never run
            // together into one paragraph.
            // Every entry on one line when they all fit, then all one size smaller, and only then
            // wrapped, so "63 mg" is never split and two entries never differ in size.
            ViewThatFits(in: .horizontal) {
                entryLines(ForgeWatchPalette.Font.title, wraps: false)
                entryLines(ForgeWatchPalette.Font.label.weight(.semibold), wraps: false)
                entryLines(ForgeWatchPalette.Font.title, wraps: true)
            }
            Text(detail)
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: ForgeWatchPalette.Metrics.actionGap) {
                Button(action: onConfirm) {
                    Text(confirmTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(.watchAction(color))
                Button(role: .cancel, action: onCancel) {
                    Text(cancelTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(.watchAction(ForgeWatchPalette.primaryText, filled: false))
            }
            .padding(.top, 4)
        }
    }
}

extension WatchConfirmCard {
    /// One line per entry ("500 ml water", "Espresso, 63 mg caffeine"), so two entries never run
    /// together into one paragraph.
    fileprivate func entryLines(_ font: SwiftUI.Font, wraps: Bool) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(title.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                Text(String(line))
                    .font(font)
                    .lineLimit(wraps ? nil : 1)
                    .fixedSize(horizontal: false, vertical: wraps)
            }
        }
        .foregroundStyle(ForgeWatchPalette.primaryText)
        .multilineTextAlignment(.center)
    }
}

/// A value picked with the Digital Crown: a large number, minus and plus, and a step. The view owns no
/// state; the caller keeps the value. On platforms without a crown it is a plain stepper.
public struct WatchCrownStepper: View {
    @Binding public var value: Double
    public var range: ClosedRange<Double>
    public var step: Double
    public var format: (Double) -> String
    public var color: Color
    /// The unit after the number ("kg"), in the data colour; nil for none.
    public var unit: String?
    /// The hero size, for the one number a screen is about (the set being logged).
    public var prominent: Bool

    public init(value: Binding<Double>, range: ClosedRange<Double>, step: Double, color: Color,
                unit: String? = nil, prominent: Bool = false, format: @escaping (Double) -> String) {
        self._value = value
        self.range = range
        self.step = step
        self.color = color
        self.unit = unit
        self.prominent = prominent
        self.format = format
    }

    public var body: some View {
        HStack(spacing: 4) {
            stepButton("minus") { value = max(range.lowerBound, value - step) }
                .accessibilityLabel(Text("-"))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(format(value))
                    .font(prominent ? ForgeWatchPalette.Font.hero : ForgeWatchPalette.Font.large)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(ForgeWatchPalette.Font.unit)
                        .foregroundStyle(color)
                }
            }
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            stepButton("plus") { value = min(range.upperBound, value + step) }
                .accessibilityLabel(Text("+"))
        }
        #if os(watchOS)
        .focusable()
        .digitalCrownRotation($value, from: range.lowerBound, through: range.upperBound, by: step,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(format(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }
}

extension WatchCrownStepper {
    /// A round minus or plus on the tile grey, a thumb-sized target that stays smaller than the number.
    fileprivate func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(ForgeWatchPalette.Font.label.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(ForgeWatchPalette.tile, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Always On: the wrist is down, so the view dims and drops its secondary parts. Apply to anything that
/// is not the core number.
public struct WatchDimmable: ViewModifier {
    #if os(watchOS)
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    #else
    private let isLuminanceReduced = false
    #endif
    public var hidesWhenDimmed: Bool

    public init(hidesWhenDimmed: Bool) { self.hidesWhenDimmed = hidesWhenDimmed }

    public func body(content: Content) -> some View {
        content
            .opacity(isLuminanceReduced ? (hidesWhenDimmed ? 0 : ForgeWatchPalette.Metrics.dimmedOpacity) : 1)
    }
}

public extension View {
    /// Dims under Always On; `hides: true` blanks secondary parts entirely.
    func watchDimmable(hides: Bool = false) -> some View { modifier(WatchDimmable(hidesWhenDimmed: hides)) }

    /// The watch canvas: true black edge to edge.
    func watchCanvas() -> some View { background(ForgeWatchPalette.canvas.ignoresSafeArea()) }
}

/// The watch's action button: a compact capsule in the data colour, dark label on a bright fill. The
/// action is clear without outweighing the value it acts on. `filled: false` is the quiet secondary one
/// (reset, minus and plus beside a primary).
public struct WatchActionButtonStyle: ButtonStyle {
    public var color: Color
    public var filled: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(color: Color, filled: Bool = true) {
        self.color = color
        self.filled = filled
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ForgeWatchPalette.Font.label.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(filled ? Color.black : color)
            .padding(.horizontal, 10)
            .frame(minHeight: ForgeWatchPalette.Metrics.actionHeight)
            .background(filled ? color : ForgeWatchPalette.tileRaised, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == WatchActionButtonStyle {
    static func watchAction(_ color: Color, filled: Bool = true) -> WatchActionButtonStyle {
        WatchActionButtonStyle(color: color, filled: filled)
    }
}

/// A workout control (End, Pause, Add set): a bright disc in the action's colour with a dark symbol, the
/// name in white below, on the tile grey. Lit like Apple's own workout controls, so each one reads at a
/// glance mid-set.
public struct WatchControlTile: View {
    public var title: String
    public var symbol: String
    public var color: Color

    public init(title: String, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    public var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(ForgeWatchPalette.Font.label.weight(.bold))
                .foregroundStyle(Color.black)
                .frame(width: 34, height: 34)
                .background(color, in: Circle())
            Text(title)
                .font(ForgeWatchPalette.Font.caption.weight(.medium))
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(color.opacity(0.18),
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Presses a `WatchControlTile` without the system's bordered plate around it.
public struct WatchPressStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == WatchPressStyle {
    static var watchPress: WatchPressStyle { WatchPressStyle() }
}
