#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining

// The Studio's drawn graphics (design round 2026-12-11, owner: "big photos, bold"; bars stay bars because they take
// little room, drawn with a soft vertical light instead of flat fills): the deep kind tile behind a session, the
// meter bar, the photo hero of a plan and the smooth curve the season band draws.
//
// Analysis migration required: no.

/// A session's kind as a deep, saturated surface: the kind colour darkened enough that white text reads on it in
/// light and dark mode, with a soft light from the top edge.
struct StudioTileBackground: View {
    let tint: Color
    var radius: CGFloat = ForgeRadius.card

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(tint)
            .overlay(shape.fill(Color.black.opacity(0.3)))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0)],
                                               startPoint: .top, endPoint: .center)))
    }
}

/// A share drawn as a bar: a quiet track and a fill in the colour with a lighter top, rounded at both ends.
struct StudioMeterBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(ForgeColor.fill)
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)],
                                                           startPoint: .top, endPoint: .bottom)))
                    .frame(width: max(proxy.size.width * min(max(value, 0), 1), height))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The plan's photo with its name, week and three figures on it: the one hero of the plan page.
struct StudioPlanHero: View {
    let plan: StudioPlan
    let currentWeek: Int?
    var height: CGFloat = 400
    /// Room above the words: under the status bar on the plan page, less inside a sheet.
    var topInset: CGFloat = 120
    /// The week's time as a figure: on the reveal, where nothing else says it; the plan page says it in its week header.
    var showsWeekTime = false

    private var photo: String {
        plan.goals.goals.first.map(StudioGoalText.photo) ?? "goalPhoto_fitness"
    }

    private var week: Int { currentWeek ?? 0 }

    var body: some View {
        // The words set the height at large text sizes; the photo fills whatever room they take.
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(StudioPlanText.title(plan))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(ForgeColor.onDarkPhoto)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(ForgeColor.onDarkPhotoSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) { figures }
                VStack(alignment: .leading, spacing: 8) { figures }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .background {
            GoalHeroImage(name: photo)
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0),
                                           .init(color: .black.opacity(0), location: 0.25),
                                           .init(color: .black.opacity(0.35), location: 0.45),
                                           .init(color: .black.opacity(0.8), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .clipped()
    }

    private var subtitle: String {
        guard let currentWeek else {
            return String(localized: "Starts \(StudioDateText.dayOfMonth(plan.startDay))")
        }
        let line = String(localized: "Week \(currentWeek + 1) of \(plan.totalWeeks)")
        return plan.phase(ofWeek: currentWeek).map { "\(line) · \(StudioPhaseText.name($0.phase))" } ?? line
    }

    @ViewBuilder private var figures: some View {
        let sessions = plan.week(week).filter { $0.minutes > 0 }
        let minutes = sessions.map(\.minutes).reduce(0, +)
        if showsWeekTime { figure(StudioStrategyText.duration(minutes), String(localized: "this week")) }
        figure("\(sessions.count)", String(localized: "studio.hero.sessions", defaultValue: "sessions"))
        figure("\(max(plan.totalWeeks - week - (currentWeek == nil ? 0 : 1), 0))",
               String(localized: "studio.hero.weeksLeft", defaultValue: "weeks left"))
    }

    private func figure(_ value: String, _ label: String) -> some View {
        StudioPhotoFigure(value: value, label: label)
    }
}

/// One figure on a photo: its name small above, the value large below, the way a scoreboard heads its columns. The
/// name stands as a column heading, so "Sessions" over a 1 reads as right as over a 3 in every language.
struct StudioPhotoFigure: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(ForgeColor.onDarkPhotoSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(.title, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(ForgeColor.onDarkPhoto)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A photo with a short line, a bold title and up to three figures on it: the head of a session sheet, of the guided
/// session and of each part of the athlete profile (design round 2026-12-11, "big photos, bold").
/// A page that opens on an edge-to-edge photo under a clear bar, the plan page's way: the photo carries the page's
/// name, and the bar takes its material and the name back once the photo has scrolled away. The page's scroll view
/// ignores the top safe area and reports `photoGone` from its header (`studioPhotoGone`).
struct StudioPhotoPageChrome: ViewModifier {
    let title: String
    let photoGone: Bool

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(photoGone ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(photoGone ? title : "")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .accessibilityHidden(!photoGone)
                }
            }
    }
}

extension View {
    func studioPhotoPage(title: String, photoGone: Bool) -> some View {
        modifier(StudioPhotoPageChrome(title: title, photoGone: photoGone))
    }

    /// Reports when this header has scrolled under the bar.
    func studioPhotoGone(_ gone: Binding<Bool>) -> some View {
        onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < 110 } action: { value in
            withAnimation(.easeOut(duration: 0.2)) { gone.wrappedValue = value }
        }
    }
}

struct StudioPhotoHeader: View {
    let photo: String
    var eyebrow: String? = nil
    let title: String
    var figures: [(value: String, label: String)] = []
    var height: CGFloat = 220
    /// The colour the photo fades into at its foot, so a header can melt into a dark stage.
    var fadesInto: Color = .black

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The title leads; the short line (whose plan, which day, which step) follows it, never above it.
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(ForgeColor.onDarkPhoto)
                    .fixedSize(horizontal: false, vertical: true)
                if let eyebrow {
                    Text(eyebrow)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(ForgeColor.onDarkPhotoSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if !figures.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) { figureViews }
                    VStack(alignment: .leading, spacing: 8) { figureViews }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 72)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .background {
            GoalHeroImage(name: photo)
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0),
                                           .init(color: .black.opacity(0), location: 0.28),
                                           .init(color: fadesInto.opacity(0.55), location: 0.62),
                                           .init(color: fadesInto.opacity(0.9), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .clipped()
    }

    @ViewBuilder private var figureViews: some View {
        ForEach(Array(figures.enumerated()), id: \.offset) { _, f in
            StudioPhotoFigure(value: f.value, label: f.label)
        }
    }
}

/// A white symbol on a deep tile of the colour: the bold replacement for a symbol on a pale square.
struct StudioDeepSymbol: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(StudioTileBackground(tint: tint, radius: size * 0.3))
            .accessibilityHidden(true)
    }
}

/// Catmull-Rom through the points as cubic curves, the control points kept inside the points' own height so a curve
/// never dips below its baseline or rises past its peak.
enum StudioSmoothPath {
    static func line(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        let minY = points.map(\.y).min() ?? 0, maxY = points.map(\.y).max() ?? 0
        func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: min(max(p.y, minY), maxY)) }
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            let c1 = clamp(CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6))
            let c2 = clamp(CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }

    static func area(_ points: [CGPoint], baseline: CGFloat) -> Path {
        var path = line(points)
        guard let first = points.first, let last = points.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: baseline))
        path.addLine(to: CGPoint(x: first.x, y: baseline))
        path.closeSubpath()
        return path
    }
}

/// The season's minutes as smooth stacked areas, one per kind, each with its colour fading towards the baseline;
/// the selected week stands in a soft column with a dot on the top curve, the event week carries a flag.
struct StudioSeasonCurve: View {
    let weeks: [StudioSeasonWeek]
    let selected: Int
    let eventWeek: Int?
    let slot: CGFloat
    let maxMinutes: Int
    /// Draws the hour lines (the plan page and the reveal); their words stand at the band's visible edge
    /// (`StudioSeasonBand`), so they stay on screen while the season scrolls. The compact band stays a bare shape.
    var labelled = false

    /// Where the curve draws a level, from the curve's top: the band places the scale's words with it.
    static func levelY(_ minutes: Int, of maxMinutes: Int, height: CGFloat) -> CGFloat {
        height - CGFloat(minutes) / CGFloat(max(maxMinutes, 1)) * (height - 16)
    }

    static func scaleLabel(_ minutes: Int) -> some View {
        Text(StudioStrategyText.duration(minutes))
            .font(.system(.caption2, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(ForgeColor.secondary)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(Capsule().fill(ForgeColor.card.opacity(0.85)))
            // The scale stays a scale at the largest sizes: past this it covers the shape it measures.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The plan's kinds in the band's fixed order, bottom of the stack first.
    private var families: [PlannedDay.Family] {
        StudioSeasonWeek.order.filter { family in weeks.contains { $0.minutes.contains { $0.family == family } } }
    }

    var body: some View {
        let families = families
        Canvas { ctx, size in
            let top: CGFloat = 16
            let usable = size.height - top
            let baseline = size.height
            func y(_ minutes: Int) -> CGFloat { baseline - CGFloat(minutes) / CGFloat(max(maxMinutes, 1)) * usable }
            func x(_ index: Int) -> CGFloat { (CGFloat(index) + 0.5) * slot }

            if let index = weeks.firstIndex(where: { $0.id == selected }) {
                let rect = CGRect(x: CGFloat(index) * slot + 2, y: 0, width: slot - 4, height: size.height)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 8, style: .continuous), with: .color(ForgeColor.fill))
            }
            // The scale: the busiest week's time and half of it as labelled lines, so the height reads as hours.
            if labelled {
                for level in [maxMinutes, maxMinutes / 2] where level > 0 {
                    let ly = y(level)
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: ly))
                    line.addLine(to: CGPoint(x: size.width, y: ly))
                    ctx.stroke(line, with: .color(ForgeColor.separator), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
            }

            // Cumulative totals per kind, drawn from the top layer down so each lower layer covers the one above.
            var cumulative = Array(repeating: 0, count: weeks.count)
            var layers: [(family: PlannedDay.Family, totals: [Int])] = []
            for family in families {
                for (i, week) in weeks.enumerated() {
                    cumulative[i] += week.minutes.first { $0.family == family }?.minutes ?? 0
                }
                layers.append((family, cumulative))
            }
            for layer in layers.reversed() {
                var points = layer.totals.enumerated().map { CGPoint(x: x($0.offset), y: y($0.element)) }
                if let first = points.first, let last = points.last {
                    points.insert(CGPoint(x: 0, y: first.y), at: 0)
                    points.append(CGPoint(x: CGFloat(weeks.count) * slot, y: last.y))
                }
                let tint = StudioKind.tint(layer.family).color
                ctx.fill(StudioSmoothPath.area(points, baseline: baseline),
                         with: .linearGradient(Gradient(colors: [tint.opacity(0.85), tint.opacity(0.35)]),
                                               startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: baseline)))
                ctx.stroke(StudioSmoothPath.line(points), with: .color(tint),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }

            if let index = weeks.firstIndex(where: { $0.id == selected }), let topLayer = layers.last {
                let point = CGPoint(x: x(index), y: y(topLayer.totals[index]))
                let dot = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
                ctx.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(ForgeColor.card))
                ctx.fill(Path(ellipseIn: dot), with: .color(StudioKind.tint(topLayer.family).color))
            }
            if let eventWeek, let index = weeks.firstIndex(where: { $0.id == eventWeek }),
               let flag = ctx.resolveSymbol(id: 0) {
                let peak = layers.last.map { y($0.totals[index]) } ?? baseline
                ctx.draw(flag, at: CGPoint(x: x(index), y: max(peak - 12, 8)))
            }
        } symbols: {
            Image(systemName: "flag.fill")
                .font(.system(.caption2, weight: .bold))
                .foregroundStyle(ForgeColor.text)
                .tag(0)
        }
        .accessibilityHidden(true)
    }
}
#endif
