import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - WatchTodayView — page 1 of the deck
//
// The day at a glance on the true black canvas. The wrist's live pulse sits beside the time; the three
// NOOP scores stand side by side as rings with their number inside and their name beneath; under them,
// last night and the stress of the moment as two small tiles; then one tile per further thing the phone
// has data for, each opening its detail page. No page title and no "as of today" stamp: the page is today
// by definition, and only an aged bundle says how old it is.
//
// Honesty carries through from the phone: a calibrating, missing or aged-out score draws an empty track
// and a dash, never a number. Every value comes from `TodayContext`, read once per drawing, so a tile and
// the page it opens agree.
struct WatchTodayView: View {
    @Environment(WatchLink.self) private var link
    @Environment(WatchLiveHR.self) private var liveHR
    var body: some View {
        let ctx = TodayContext(link: link)
        ScrollView {
            VStack(alignment: .leading, spacing: ForgeWatchPalette.Metrics.spacing) {
                if link.needsAppUpdate { TodayUpdateBanner() }
                if ctx.hasNothing {
                    TodayEmptyState()
                } else {
                    TodayHero(ctx: ctx)
                    TodayGlance(ctx: ctx)
                    if link.isWaitingForPhone { TodayWaitingLine() }
                    TodayTiles(ctx: ctx)
                }
            }
            .scenePadding(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize)
        .watchCanvas()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { TodayPulse(liveHR: liveHR) }
        }
        .onAppear { liveHR.start() }
        .onDisappear { liveHR.stop() }
    }
}

// MARK: - Hero: the three scores side by side, the pulse beside the time

struct TodayHero: View {
    let ctx: TodayContext

    var body: some View {
        let scores = ctx.scores
        // One label size for all three: the compact one as soon as any name is long.
        let compact = (scores.map(\.label.count).max() ?? 0) > 9
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(scores) { score in
                    NavigationLink(value: score.detail) { TodayScoreRing(score: score, compactLabel: compact) }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                }
            }
            // Fresh scores carry no stamp; only an aged bundle says how old it is.
            if let snap = ctx.snapshot, snap.isStale(now: ctx.now) {
                Text(String(localized: "stale · \(snap.freshnessText(now: ctx.now))"))
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .watchDimmable()
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 4)
    }
}

/// One score: its ring over a track in its own colour, the number inside in that colour (a dash, or a
/// dash and "cal" while calibrating), the name beneath in capitals.
struct TodayScoreRing: View {
    let score: TodayScore
    var compactLabel = false
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .inset(by: ForgeWatchPalette.Metrics.ringLine / 2)
                    .stroke(score.color.opacity(0.25), lineWidth: ForgeWatchPalette.Metrics.ringLine)
                if let fraction = score.fraction {
                    Circle()
                        .inset(by: ForgeWatchPalette.Metrics.ringLine / 2)
                        .trim(from: 0, to: max(0.001, min(1, fraction)))
                        .stroke(score.color, style: StrokeStyle(lineWidth: ForgeWatchPalette.Metrics.ringLine,
                                                                lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: score.color.opacity(isLuminanceReduced ? 0 : 0.5), radius: 4)
                }
                number
                    .padding(ForgeWatchPalette.Metrics.ringLine + 3)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(score.label.uppercased())
                .font(compactLabel ? ForgeWatchPalette.Font.ringLabelCompact : ForgeWatchPalette.Font.ringLabel)
                .tracking(0.3)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .watchDimmable()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.label)
        .accessibilityValue(score.numberText ?? String(localized: "Needs more data"))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var number: some View {
        if let text = score.numberText {
            Text(text)
                .font(ForgeWatchPalette.Font.large)
                .foregroundStyle(score.color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        } else {
            VStack(spacing: 0) {
                Text("–")
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
                if score.calibrating && !score.stale {
                    Text("cal")
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(score.color)
                }
            }
        }
    }
}

/// The wrist's own pulse beside the time: a heart beating at the measured rate and the number. A dash
/// until the first sample lands; the heart alone, dimmed, when Health access was refused.
struct TodayPulse: View {
    let liveHR: WatchLiveHR
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        HStack(spacing: 3) {
            WatchBeatingHeart(bpm: liveHR.denied ? nil : liveHR.bpm,
                              color: liveHR.denied ? ForgeWatchPalette.tertiaryText : ForgeWatchPalette.heart)
            if !liveHR.denied {
                Text(liveHR.bpm.map { "\($0)" } ?? "–")
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .contentTransition(.numericText())
                    .animation(isLuminanceReduced ? nil : .snappy, value: liveHR.bpm)
            }
        }
        .font(ForgeWatchPalette.Font.title)
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Heart rate"))
        .accessibilityValue(liveHR.denied ? Text("HR unavailable")
                                          : Text(liveHR.bpm.map { "\($0) bpm" } ?? "–"))
    }
}

// MARK: - Glance: last night and the stress of the moment

/// Two small tiles under the rings, so the first screen answers "how did I sleep" and "how am I now"
/// without scrolling. Each opens its detail page; the list below does not repeat them.
struct TodayGlance: View {
    let ctx: TodayContext

    var body: some View {
        let stress = ctx.stressTrace.flatMap { trace in ctx.stressNow.map { (trace, $0) } }
        if ctx.sleep != nil || stress != nil {
            HStack(spacing: ForgeWatchPalette.Metrics.spacing) {
                if let sleep = ctx.sleep {
                    NavigationLink(value: TodayDetail.rest) {
                        TodayGlanceTile(symbol: "bed.double.fill", color: ForgeWatchPalette.rest,
                                        value: TodayFormat.duration(minutes: sleep.totalMin)) {
                            TodayStageBar(sleep: sleep)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Last night"))
                }
                if let (trace, now) = stress {
                    NavigationLink(value: TodayDetail.stress) {
                        TodayGlanceTile(symbol: "waveform.path.ecg", color: ForgeWatchPalette.stress,
                                        value: StressTrace.formatLevel(now)) {
                            TodaySparkline(trace: trace, domain: 0...StressTrace.domainMax,
                                           color: ForgeWatchPalette.stress)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Stress"))
                }
            }
        }
    }
}

struct TodayGlanceTile<Accessory: View>: View {
    let symbol: String
    let color: Color
    let value: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        // The value gets the whole width; the symbol leads the small picture beneath it.
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(ForgeWatchPalette.Font.title)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(color)
                accessory
                    .frame(height: 12)
                    .clipped()
                    .watchDimmable()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile,
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }
}

// MARK: - Banners and empty state

struct TodayUpdateBanner: View {
    var body: some View {
        Label("Update NOOP on your iPhone", systemImage: "arrow.down.app.fill")
            .font(ForgeWatchPalette.Font.label)
            .foregroundStyle(ForgeWatchPalette.caution)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(ForgeWatchPalette.Metrics.tilePadding)
            .background(ForgeWatchPalette.tile,
                        in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }
}

struct TodayWaitingLine: View {
    var body: some View {
        Label("Waiting for iPhone", systemImage: "arrow.triangle.2.circlepath")
            .font(ForgeWatchPalette.Font.caption)
            .foregroundStyle(ForgeWatchPalette.tertiaryText)
            .watchDimmable()
    }
}

struct TodayEmptyState: View {
    var body: some View {
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            Image(systemName: "iphone.gen3")
                .font(.title2)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
            Text("Open NOOP on your iPhone to sync")
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .multilineTextAlignment(.center)
            Text("Your Charge, Effort and Rest appear here once the phone has sent them.")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
                .multilineTextAlignment(.center)
                .watchDimmable()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.top, 20)
    }
}

// MARK: - Tiles

/// One tile per thing the phone has data for, in the order a day reads them. A tile without data is
/// left out rather than drawn empty.
struct TodayTiles: View {
    let ctx: TodayContext

    var body: some View {
        // Two groups: a view builder block takes at most ten children.
        VStack(spacing: ForgeWatchPalette.Metrics.spacing) {
            Group {
                // Last night and stress sit under the rings (`TodayGlance`), not again here.
                if let trace = ctx.hrTrace, let range = ctx.hrRange {
                    link(.heartRate) {
                        WatchTile(title: String(localized: "Heart rate today"), symbol: "heart.fill",
                                  color: ForgeWatchPalette.heart) {
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("\(range.low)–\(range.high)")
                                        .font(ForgeWatchPalette.Font.value)
                                        .foregroundStyle(ForgeWatchPalette.primaryText)
                                    Text("bpm")
                                        .font(ForgeWatchPalette.Font.caption)
                                        .foregroundStyle(ForgeWatchPalette.tertiaryText)
                                }
                                .fixedSize()
                                TodaySparkline(trace: trace, color: ForgeWatchPalette.heart)
                                    .frame(height: 26)
                                    .watchDimmable()
                            }
                        }
                    }
                }
                if ctx.showsWater { link(.water) { TodayWaterTile(ctx: ctx) } }
                if ctx.showsCaffeine {
                    link(.caffeine) {
                        WatchTile(title: String(localized: "Caffeine"), symbol: "cup.and.saucer.fill",
                                  color: ForgeWatchPalette.caffeine) {
                            TodayValueLine(value: TodayFormat.whole(ctx.caffeineMg), unit: String(localized: "mg"))
                            if let cutoff = ctx.caffeine?.cutoff {
                                TodayCaption(String(localized: "Cutoff \(TodayFormat.time(cutoff))"))
                            }
                        }
                    }
                }
                if let momentum = ctx.momentum {
                    link(.momentum) {
                        WatchTile(title: String(localized: "Momentum"), symbol: "chart.line.uptrend.xyaxis",
                                  color: ForgeWatchPalette.positive) {
                            if let score = momentum.score {
                                TodayValueLine(value: TodayFormat.whole(score), unit: nil)
                            }
                            if !momentum.headline.isEmpty { TodayCaption(momentum.headline) }
                        }
                    }
                }
            }
            Group {
                if ctx.showsGoals { link(.goals) { TodayGoalsTile(ctx: ctx) } }
                if let session = ctx.nextSession {
                    link(.nextSession) {
                        WatchTile(title: String(localized: "Next session"), symbol: session.symbol,
                                  color: ForgeWatchPalette.training) {
                            Text(session.title)
                                .font(ForgeWatchPalette.Font.value)
                                .foregroundStyle(ForgeWatchPalette.primaryText)
                                .lineLimit(2)
                            if let at = session.at { TodayCaption(TodayFormat.time(at)) }
                        }
                    }
                }
                if let energy = ctx.energy, energy.activeKcal != nil || energy.totalKcal != nil {
                    link(.energy) {
                        WatchTile(title: String(localized: "Energy"), symbol: "flame.fill", color: ForgeWatchPalette.effort) {
                            if let active = energy.activeKcal {
                                TodayValueLine(value: TodayFormat.whole(active), unit: String(localized: "kcal active"))
                            } else if let total = energy.totalKcal {
                                TodayValueLine(value: TodayFormat.whole(total), unit: String(localized: "kcal"))
                            }
                        }
                    }
                }
                if let cycle = ctx.cycle {
                    link(.cycle) {
                        WatchTile(title: String(localized: "Cycle"), symbol: "circle.dotted.circle",
                                  color: ForgeWatchPalette.journal) {
                            if let day = cycle.dayOfCycle {
                                TodayValueLine(value: String(localized: "Day \(day)"), unit: nil)
                            }
                            if !cycle.phase.isEmpty { TodayCaption(cycle.phase) }
                        }
                    }
                }
                if let strap = ctx.strap {
                    link(.strap) {
                        WatchTile(title: String(localized: "Strap"), symbol: "sensor.tag.radiowaves.forward.fill",
                                  color: ForgeWatchPalette.secondaryText) {
                            if let battery = strap.batteryPercent {
                                TodayValueLine(value: "\(Int(battery.rounded()))", unit: "%")
                            }
                            if let alarm = strap.nextAlarm {
                                TodayCaption(String(localized: "Alarm \(TodayFormat.time(alarm))"))
                            }
                        }
                    }
                }
                if !ctx.vitals.isEmpty {
                    link(.vitals) {
                        WatchTile(title: String(localized: "Vitals"), symbol: "lungs.fill", color: ForgeWatchPalette.breathe) {
                            let outside = ctx.vitals.filter { $0.inRange == false }.count
                            TodayValueLine(value: outside == 0 ? String(localized: "In range")
                                                               : String(localized: "\(outside) outside"),
                                           unit: nil)
                        }
                    }
                }
                if let weight = ctx.weight, let latest = weight.latest {
                    link(.weight) {
                        WatchTile(title: String(localized: "Weight"), symbol: "scalemass.fill",
                                  color: ForgeWatchPalette.weight) {
                            TodayValueLine(value: latest.value.formatted(.number.precision(.fractionLength(1))),
                                           unit: weight.unit)
                            if let change = weight.change {
                                TodayCaption(String(localized: "\(TodayFormat.signed(change)) \(weight.unit) over 30 days"))
                            }
                        }
                    }
                }
                if !ctx.trend.isEmpty {
                    link(.trend) {
                        WatchTile(title: String(localized: "7-day trend"), symbol: "chart.bar.fill",
                                  color: ForgeWatchPalette.charge) {
                            TodayWeekBars(bars: ctx.trend.suffix(7).enumerated().map { i, d in
                                TodayWeekBars.Bar(id: i, letter: TodayFormat.weekday(d.day), value: d.charge)
                            }, color: ForgeWatchPalette.charge, height: 24)
                            .watchDimmable()
                        }
                    }
                }
            }
        }
    }

    private func link<Content: View>(_ detail: TodayDetail, @ViewBuilder _ content: () -> Content) -> some View {
        let label = content()
        return NavigationLink(value: detail) { label }
            .buttonStyle(.plain)
    }
}

struct TodayWaterTile: View {
    let ctx: TodayContext

    var body: some View {
        WatchTile(title: String(localized: "Water"), symbol: "drop.fill", color: ForgeWatchPalette.hydration) {
            TodayValueLine(value: TodayFormat.whole(ctx.hydrationMl), unit: String(localized: "ml"))
            if let goal = ctx.hydrationGoalMl, goal > 0 {
                ProgressView(value: min(1, ctx.hydrationMl / goal))
                    .tint(ForgeWatchPalette.hydration)
                    .watchDimmable()
                TodayCaption(String(localized: "of \(TodayFormat.whole(goal)) ml"))
            }
        }
    }
}

struct TodayGoalsTile: View {
    let ctx: TodayContext

    var body: some View {
        WatchTile(title: String(localized: "Goals"), symbol: "target", color: ForgeWatchPalette.positive) {
            if let goal = ctx.goals?.goal(for: nil) {
                Text(goal.name)
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .lineLimit(1)
                ProgressView(value: min(1, max(0, goal.fraction)))
                    .tint(ForgeWatchPalette.positive)
                    .watchDimmable()
                TodayCaption(goal.headline)
            } else if let summary = ctx.goals?.summary, !summary.isEmpty {
                TodayCaption(summary)
            }
        }
    }
}

// MARK: - Small text pieces

/// A tile's big value with an optional unit.
struct TodayValueLine: View {
    let value: String
    let unit: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(ForgeWatchPalette.Font.large)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let unit {
                Text(unit)
                    .font(ForgeWatchPalette.Font.unit)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
        }
    }
}

struct TodayCaption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(ForgeWatchPalette.Font.caption)
            .foregroundStyle(ForgeWatchPalette.secondaryText)
            .lineLimit(2)
            .watchDimmable()
    }
}
