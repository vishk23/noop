import SwiftUI
import StrandDesign

/// The surfaces the journal draws on, set by its host: the iPhone's Forge page hands in its glass card and fill
/// so the journal sits on the same picture and in the same cards as Today; the Mac keeps the plain surfaces.
///
/// Analysis migration required: no.
struct JournalStyle {
    /// The fill of a section card.
    var card: Color = StrandPalette.surfaceRaised
    /// The fill of a tile or control inside a card.
    var fill: Color = StrandPalette.surfaceInset
    /// The fine light edge around a card or row.
    var edge: Color = StrandPalette.hairline
    var cardRadius: CGFloat = 22
    var tileRadius: CGFloat = 16
}

private struct JournalStyleKey: EnvironmentKey {
    static let defaultValue = JournalStyle()
}

extension EnvironmentValues {
    var journalStyle: JournalStyle {
        get { self[JournalStyleKey.self] }
        set { self[JournalStyleKey.self] = newValue }
    }
}

/// One section of the journal in its host's card, with an optional wash of the section's colour from the top.
struct JournalCard<Content: View>: View {
    var wash: Color?
    @ViewBuilder var content: () -> Content
    @Environment(\.journalStyle) private var style

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Today's card: the fill and an optional wash, no rim, so the journal reads as part of the same app.
                ZStack {
                    shape.fill(style.card)
                    if let wash {
                        shape.fill(LinearGradient(colors: [wash.opacity(0.22), wash.opacity(0)],
                                                  startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7)))
                    }
                }
            }
    }
}

/// No and yes side by side, the chosen one raised: what a tap does is always in view. The host takes an answer
/// back when its chosen side is tapped again (`pick` gets that side), so an unanswered row needs no third mark;
/// VoiceOver reaches the same through a Clear action, which calls `pick(.open)`. A suggestion shows its proposed
/// answer with a dashed edge until it is confirmed.
struct JournalAnswerSwitch: View {
    enum Choice { case no, open, yes }
    let state: Choice
    var suggested = false
    let tint: Color
    let pick: (Choice) -> Void
    @Environment(\.journalStyle) private var style
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            segment(.no, symbol: "xmark", label: String(localized: "No"))
            segment(.yes, symbol: "checkmark", label: String(localized: "Yes"))
        }
        .padding(2)
        // A dark well on dark cards; on a light card a faint ink well instead of a grey slab.
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(colorScheme == .dark ? Color.black.opacity(0.22) : StrandPalette.textPrimary.opacity(0.06)))
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if state != .open && !suggested {
                Button(String(localized: "Clear")) { pick(.open) }
            }
        }
    }

    private func segment(_ choice: Choice, symbol: String, label: String) -> some View {
        let on = state == choice
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { pick(choice) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: on ? .bold : .medium))
                .foregroundStyle(on ? (choice == .yes ? tint : StrandPalette.textPrimary) : StrandPalette.textSecondary)
                .frame(width: 44, height: 36)
                .background {
                    if on {
                        shape.fill(choice == .yes ? tint.opacity(0.22) : style.fill)
                    }
                }
                .overlay {
                    if on && suggested {
                        shape.strokeBorder(tint.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A yellow smiley for the feeling scales (owner 2026-12-12: the line faces were hard to tell apart). Five clearly
/// different faces from the worst step (0) to the best (4): sad brows and a deep frown, a frown, a straight mouth, a
/// smile, and a wide open grin with laughing eyes. The tense end of the tension scale bites its teeth instead.
struct JournalSmiley: View {
    /// 0 the worst step … 4 the best.
    let mood: Int
    var tense = false
    var size: CGFloat = 28

    var body: some View {
        let m = max(0, min(4, mood))
        ZStack {
            Circle().fill(StrandPalette.signalYellow)
            JournalSmileyFills(mood: m).fill(StrandPalette.inkOnBright)
            JournalSmileyLines(mood: m, tense: tense)
                .stroke(StrandPalette.inkOnBright,
                        style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// The filled parts: the eyes as dots (not on the best step, whose eyes laugh) and the best step's open mouth.
private struct JournalSmileyFills: Shape {
    let mood: Int

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        if mood < 4 {
            for dx in [-r * 0.34, r * 0.34] {
                p.addEllipse(in: CGRect(x: c.x + dx - r * 0.085, y: c.y - r * 0.32, width: r * 0.17, height: r * 0.24))
            }
        } else {
            let y = c.y + r * 0.12
            p.move(to: CGPoint(x: c.x - r * 0.48, y: y))
            p.addLine(to: CGPoint(x: c.x + r * 0.48, y: y))
            p.addQuadCurve(to: CGPoint(x: c.x - r * 0.48, y: y), control: CGPoint(x: c.x, y: y + r * 0.78))
            p.closeSubpath()
        }
        return p
    }
}

/// The drawn lines: brows on the worst step, laughing eyes on the best, and every mouth but the open one.
private struct JournalSmileyLines: Shape {
    let mood: Int
    let tense: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * r, y: c.y + y * r) }
        switch mood {
        case 0:
            // Brows: sad ones rise to the middle, a tense face's fall to it.
            let inner: CGFloat = tense ? -0.42 : -0.62, outer: CGFloat = tense ? -0.6 : -0.44
            p.move(to: pt(-0.56, outer)); p.addLine(to: pt(-0.18, inner))
            p.move(to: pt(0.56, outer)); p.addLine(to: pt(0.18, inner))
            if tense {
                // Teeth set: a zigzag mouth.
                p.move(to: pt(-0.44, 0.42))
                for (i, x) in stride(from: -0.30 as CGFloat, through: 0.44, by: 0.148).enumerated() {
                    p.addLine(to: pt(x, i % 2 == 0 ? 0.30 : 0.42))
                }
            } else {
                p.move(to: pt(-0.42, 0.52)); p.addQuadCurve(to: pt(0.42, 0.52), control: pt(0, 0.08))
            }
        case 1:
            p.move(to: pt(-0.36, 0.46)); p.addQuadCurve(to: pt(0.36, 0.46), control: pt(0, 0.26))
        case 2:
            p.move(to: pt(-0.34, 0.38)); p.addLine(to: pt(0.34, 0.38))
        case 3:
            p.move(to: pt(-0.42, 0.24)); p.addQuadCurve(to: pt(0.42, 0.24), control: pt(0, 0.66))
        default:
            for x in [-0.34 as CGFloat, 0.34] {
                p.move(to: pt(x - 0.15, -0.16)); p.addQuadCurve(to: pt(x + 0.15, -0.16), control: pt(x, -0.46))
            }
        }
        return p
    }
}

/// The glyph for one step of a feeling scale: a yellow smiley for the feelings, the battery for energy.
struct JournalScaleGlyph: View {
    let scale: String
    let step: Int
    let color: Color

    var body: some View {
        switch scale {
        case "energy":
            Image(systemName: Self.battery[max(0, min(4, step - 1))])
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(color)
        default:
            // The good end is the high step, except on the scales whose low end is the good one.
            let i = max(0, min(4, step - 1))
            JournalSmiley(mood: JournalTint.lowIsGood.contains(scale) ? 4 - i : i, tense: scale == "tension")
        }
    }

    private static let battery = ["battery.0percent", "battery.25percent", "battery.50percent",
                                  "battery.75percent", "battery.100percent"]
}
