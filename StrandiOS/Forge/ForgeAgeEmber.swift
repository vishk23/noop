#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// The AgeLess page's face: the gap between the AgeLess age and the birthday age as one large figure inside an
/// open ring. Zero is at the top; the ring runs left for years younger and right for years older. A ribbon of
/// fine strands flows along it from the top to the point the gap reaches, never twice the same, with a bright
/// tip at its end; a hollow dashed marker shows where six more months at the current pace lead. The strands
/// move on slow waves of unequal speed so the motion never repeats visibly. At rest (the Health card, Reduce
/// Motion) it draws one clean glowing arc instead, since a frozen ribbon reads as a tangle.
struct ForgeAgeEmber: View {
    let actual: Double
    let age: Double
    /// Where six more months at the current pace lead; nil without a pace.
    let projected: Double?
    /// The sentence a screen reader gets in place of the picture.
    let spoken: String
    /// A smaller, still picture for the Health tab card: same ring, the resting arc, no motion.
    var compact = false

    private var k: Double { compact ? 0.62 : 1 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    /// The ring is open at the bottom: this far from the top to either end, in radians.
    private static let halfSpan = 140.0 * .pi / 180
    private static let strands = 14

    private var gap: Double { age - actual }
    private var younger: Bool { gap <= 0 }
    private var tint: Color { younger ? ForgeColor.charge : ForgeColor.effort }
    private var ink: Color { younger ? ForgeColor.chargeInk : ForgeColor.effortInk }
    private var steady: Bool { abs(gap) < 0.5 }
    /// Drawn as one resting frame: the small card never moves, and the large one rests when motion is quieted.
    private var still: Bool { compact || motion.poseStill(reduceMotion) }

    /// Years of gap as an angle from the top. It saturates, so a large gap still fits the ring and a small one
    /// stays visible; it only ever grows with the gap.
    private func angle(years: Double) -> Double {
        let share = 1 - exp(-abs(years) / 3.5)
        return max(0.14, share * Self.halfSpan)
    }

    var body: some View {
        ZStack {
            // Still under Reduce Motion, Low Power Mode and "Reduce motion in NOOP" (`NoopMotionState`), and on the
            // small card: the resting frame is drawn with no timeline behind it, as a paused one keeps rendering.
            if still {
                Canvas { context, size in draw(&context, size: size, t: 0) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    Canvas { context, size in
                        draw(&context, size: size, t: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
            VStack(spacing: 2) {
                Text(HealthspanSection.years(abs(gap)))
                    .font(ForgeFont.rounded(compact ? 36 : 84, .light))
                    .monospacedDigit()
                    .foregroundStyle(ForgeColor.text)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(steady ? String(localized: "years from your birthday")
                     : younger ? String(localized: "years younger") : String(localized: "years older"))
                    .font(.system(compact ? .caption : .title3, weight: .semibold))
                    .foregroundStyle(ink)
            }
            .frame(maxWidth: compact ? 92 : 190)
        }
        .frame(height: compact ? 126 : 330)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken))
    }

    // MARK: Drawing

    /// A point on the ring `a` radians from the top (positive to the right), `r` out from the centre.
    private func point(_ c: CGPoint, _ r: Double, _ a: Double) -> CGPoint {
        CGPoint(x: c.x + CGFloat(sin(a) * r), y: c.y - CGFloat(cos(a) * r))
    }

    /// A stable pseudo-random value in 0..<1 per strand and channel.
    private func unit(_ k: Int, _ channel: Double) -> Double {
        let v = sin(Double(k + 1) * channel) * 43758.5453
        return v - v.rounded(.down)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let radius = min(size.width / 2 - (compact ? 22 : 34), 118.0 * k)
        let c = CGPoint(x: size.width / 2, y: radius + (compact ? 24 : 52))
        let sign: Double = younger ? -1 : 1
        let end = angle(years: gap)

        // A soft warmth inside the ring.
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)),
                 with: .radialGradient(Gradient(colors: [tint.opacity(0.16), tint.opacity(0)]),
                                       center: c, startRadius: 0, endRadius: radius))

        // The open track, zero at the top.
        var track = Path()
        track.addArc(center: c, radius: radius, startAngle: .radians(-.pi / 2 - Self.halfSpan),
                     endAngle: .radians(-.pi / 2 + Self.halfSpan), clockwise: false)
        ctx.stroke(track, with: .color(ForgeColor.separator), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

        if still {
            drawGauge(&ctx, c: c, radius: radius, sign: sign, end: end)
        } else {
            drawRibbon(&ctx, c: c, radius: radius, sign: sign, end: end, t: t)
        }

        // Where six more months at the current pace lead: hollow and dashed, on the same ring.
        if let projected {
            let gapThen = projected - actual
            let m = point(c, radius, (gapThen <= 0 ? -1 : 1) * angle(years: gapThen))
            ctx.stroke(Path(ellipseIn: CGRect(x: m.x - 6.5, y: m.y - 6.5, width: 13, height: 13)),
                       with: .color(ink), style: StrokeStyle(lineWidth: 1.6, dash: [2.5, 2.5]))
        }

        // The ring's names: zero at the top, younger and older at the open ends.
        let small = Font.system(.footnote, weight: .semibold)
        ctx.draw(ctx.resolve(Text("0").font(small).foregroundStyle(ForgeColor.secondary)), at: point(c, radius + 20, 0))
        if compact { return }
        let leftEnd = point(c, radius, -Self.halfSpan), rightEnd = point(c, radius, Self.halfSpan)
        ctx.draw(ctx.resolve(Text("younger").font(small).foregroundStyle(ForgeColor.secondary)),
                 at: CGPoint(x: leftEnd.x + 8, y: leftEnd.y + 22))
        ctx.draw(ctx.resolve(Text("older").font(small).foregroundStyle(ForgeColor.secondary)),
                 at: CGPoint(x: rightEnd.x - 8, y: rightEnd.y + 22))
    }

    /// The resting picture (the Health card, and the page when motion is quieted): one clean glowing arc from
    /// zero to the gap, like the app's rings, with a lit tip. A frozen frame of the ribbon read as a tangle.
    private func drawGauge(_ ctx: inout GraphicsContext, c: CGPoint, radius: Double, sign: Double, end: Double) {
        var arc = Path()
        arc.addArc(center: c, radius: radius, startAngle: .radians(-.pi / 2),
                   endAngle: .radians(-.pi / 2 + sign * end), clockwise: sign < 0)
        let line = compact ? 9.0 : 14.0
        // A soft glow: the same arc wider and faint, a few layers, no filter.
        for (w, a) in [(line * 3.2, 0.05), (line * 2.3, 0.08), (line * 1.6, 0.12)] {
            ctx.stroke(arc, with: .color(tint.opacity(a)), style: StrokeStyle(lineWidth: w, lineCap: .round))
        }
        let top = point(c, radius, 0), tipPoint = point(c, radius, sign * end)
        ctx.stroke(arc, with: .linearGradient(Gradient(colors: [tint.opacity(0.55), tint]),
                                              startPoint: top, endPoint: tipPoint),
                   style: StrokeStyle(lineWidth: line, lineCap: .round))
        // The lit tip: a small bright core inside the round cap.
        let core = line * 0.28
        ctx.fill(Path(ellipseIn: CGRect(x: tipPoint.x - core, y: tipPoint.y - core, width: core * 2, height: core * 2)),
                 with: .color(Color.white.opacity(0.9)))
    }

    /// The moving picture: fine strands flowing from zero to the gap, motes drifting along, a bright tip.
    private func drawRibbon(_ ctx: inout GraphicsContext, c: CGPoint, radius: Double, sign: Double, end: Double, t: Double) {
        // The ribbon: fine strands that leave the top together, fan out on slow, wide waves and gather again at
        // the tip, like silk. Low frequencies only, so nothing ever looks tangled.
        let breath = sin(t * 0.3) * 0.5 + 0.5
        func strand(_ k: Int) -> Path {
            let f = 0.55 + 0.9 * unit(k, 12.9898)
            let phase = unit(k, 37.719) * 2 * .pi
            let drift = 0.16 + 0.22 * unit(k, 53.17)
            let f2 = 1.4 + 1.2 * unit(k, 78.233), phase2 = unit(k, 93.989) * 2 * .pi, drift2 = 0.12 + 0.16 * unit(k, 29.43)
            let amp = radius * (0.07 + 0.10 * unit(k, 61.7)), amp2 = radius * 0.02
            var path = Path()
            let steps = 100
            for i in 0...steps {
                let s = Double(i) / Double(steps)
                // Gathered at the top, loosest around two thirds of the way, gathered again at the tip.
                let envelope = pow(sin(.pi * pow(s, 0.8)), 1.1) * (0.75 + 0.25 * breath)
                let wave = amp * sin(2 * .pi * f * s + phase + t * drift) + amp2 * sin(2 * .pi * f2 * s + phase2 - t * drift2)
                let pt = point(c, radius + wave * envelope, sign * s * end)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            return path
        }
        let tipPoint = point(c, radius, sign * end)
        let top = point(c, radius, 0)
        let along = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [tint.opacity(0.5), tint.opacity(0.95)]), startPoint: top, endPoint: tipPoint)
        let paleAlong = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color.white.opacity(0.25), Color.white.opacity(0.7)]), startPoint: top, endPoint: tipPoint)

        // A light glow under the ribbon: a few wide, faint strokes stacked, no filter, so it has no hard edge.
        for (i, w) in [34.0, 24.0, 15.0].enumerated() {
            for k in stride(from: 0, to: Self.strands, by: 4) {
                ctx.stroke(strand(k), with: .color(tint.opacity(0.035 + 0.01 * Double(i))),
                           style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            }
        }
        // Volume: the same arc drawn very wide and very faint, so the ribbon sits in a soft body of colour.
        var body = Path()
        body.addArc(center: c, radius: radius, startAngle: .radians(-.pi / 2),
                    endAngle: .radians(-.pi / 2 + sign * end), clockwise: sign < 0)
        for (w, a) in [(78.0, 0.02), (66.0, 0.02), (54.0, 0.025), (44.0, 0.03), (34.0, 0.035)] {
            ctx.stroke(body, with: .color(tint.opacity(a)), style: StrokeStyle(lineWidth: w * k, lineCap: .round))
        }
        // Motes drifting along the ribbon: slow, each its own speed, size and distance, fading at both ends.
        for i in 0..<46 {
            let speed = 0.012 + 0.02 * unit(i, 3.7)
            var s = (unit(i, 11.3) + t * speed).truncatingRemainder(dividingBy: 1)
            if s < 0 { s += 1 }
            let spread = (unit(i, 23.9) - 0.5) * radius * 0.34
            let sway = sin(t * (0.2 + 0.3 * unit(i, 5.1)) + unit(i, 8.8) * 6.28) * radius * 0.03
            let pt = point(c, radius + spread + sway, sign * s * end)
            let fade = pow(sin(.pi * s), 0.8)
            let size = 1.3 + 2.4 * unit(i, 41.3)
            let twinkle = 0.65 + 0.35 * sin(t * (0.6 + unit(i, 9.1)) + Double(i))
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - size, y: pt.y - size, width: size * 2, height: size * 2)),
                     with: .color((i % 3 == 0 ? Color.white : tint).opacity(0.75 * fade * twinkle)))
        }
        for k in 0..<Self.strands {
            let width = 0.8 + 0.9 * unit(k, 7.7)
            ctx.stroke(strand(k), with: .color(tint.opacity(0.14)),
                       style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
            ctx.stroke(strand(k), with: k % 3 == 0 ? paleAlong : along,
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }

        // The bright tip.
        let tip = point(c, radius, sign * end)
        ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 16, y: tip.y - 16, width: 32, height: 32)),
                 with: .radialGradient(Gradient(colors: [tint.opacity(0.6), tint.opacity(0)]), center: tip, startRadius: 0, endRadius: 16))
        ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)), with: .color(tint))
    }
}
#endif
