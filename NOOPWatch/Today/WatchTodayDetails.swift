import SwiftUI
import Charts
import WatchKit
import StrandDesign
import StrandWatchLink

// MARK: - Today detail pages
//
// One page per tile or ring. Each reads the same `TodayContext` as the tile that opened it, so the
// number on the tile and the number on the page are one value. A page whose data is gone (the phone sent
// a newer bundle without it) says so instead of drawing zeros.

/// The page for a detail key.
struct TodayDetailView: View {
    let detail: TodayDetail

    var body: some View {
        switch detail {
        case .charge: TodayChargeDetail()
        case .effort: TodayEffortDetail()
        case .rest: TodayRestDetail()
        case .stress: TodayStressDetail()
        case .heartRate: TodayHeartRateDetail()
        case .water: TodayWaterDetail()
        case .caffeine: TodayCaffeineDetail()
        case .momentum: TodayMomentumDetail()
        case .goals: TodayGoalsDetail()
        case .nextSession: TodayNextSessionDetail()
        case .energy: TodayEnergyDetail()
        case .cycle: TodayCycleDetail()
        case .strap: TodayStrapDetail()
        case .vitals: TodayVitalsDetail()
        case .weight: TodayWeightDetail()
        case .trend: TodayTrendDetail()
        }
    }
}

// MARK: - Page chrome

/// A detail page: a vertical scroll on the true black canvas under a short title.
struct TodayPage<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ForgeWatchPalette.Metrics.spacing + 2) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize)
        .watchCanvas()
        .navigationTitle(title)
    }
}

/// A label and its value on one line.
struct TodayRow: View {
    let label: String
    let value: String
    var color: Color = ForgeWatchPalette.primaryText

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small section heading.
struct TodaySectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(ForgeWatchPalette.Font.caption)
            .foregroundStyle(ForgeWatchPalette.tertiaryText)
            .padding(.top, 4)
    }
}

/// The note a page shows when its data is not there.
struct TodayNoData: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(ForgeWatchPalette.Font.caption)
            .foregroundStyle(ForgeWatchPalette.tertiaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A score's ring beside its big number (or "Needs more data").
struct TodayScoreHero: View {
    let score: TodayScore
    let ctx: TodayContext

    var body: some View {
        HStack(spacing: 10) {
            WatchRing(fraction: score.fraction, color: score.color)
                .frame(width: 46, height: 46)
            WatchMetricHero(label: nil, value: score.numberText, unit: nil, color: score.color,
                            placeholder: score.placeholder(snapshot: ctx.snapshot, now: ctx.now))
        }
    }
}

/// A value against the wearer's usual range: the figure, the band and the band's bounds.
struct TodayRangeBlock: View {
    let title: String
    let value: Double?
    let unit: String
    let usual: FitnessWidgetSnapshot.Usual?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(color)
                Spacer(minLength: 4)
                Text(value.map { "\(TodayFormat.whole($0)) \(unit)" } ?? "–")
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(value == nil ? ForgeWatchPalette.tertiaryText : ForgeWatchPalette.primaryText)
            }
            if let usual {
                TodayBandBar(value: value, usual: usual, color: color)
                Text("Usual \(TodayFormat.whole(usual.low))–\(TodayFormat.whole(usual.high)) \(unit)")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
                    .watchDimmable()
            }
        }
        .padding(ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile,
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Charge

struct TodayChargeDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        let drivers = ctx.stale ? [] : (ctx.bundle?.chargeDrivers ?? [])
        TodayPage(DomainTheme.charge.productName) {
            TodayScoreHero(score: ctx.score(.charge), ctx: ctx)
            if !drivers.isEmpty {
                TodaySectionTitle(String(localized: "What moved it"))
                ForEach(drivers) { driver in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: driver.direction > 0 ? "arrow.up" : driver.direction < 0 ? "arrow.down" : "minus")
                            .font(ForgeWatchPalette.Font.caption)
                            .foregroundStyle(driver.direction > 0 ? ForgeWatchPalette.positive
                                             : driver.direction < 0 ? ForgeWatchPalette.negative
                                             : ForgeWatchPalette.tertiaryText)
                        Text(driver.name)
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(ForgeWatchPalette.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(driver.valueText)
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(ForgeWatchPalette.secondaryText)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if ctx.hrv != nil || ctx.hrvUsual != nil {
                TodayRangeBlock(title: String(localized: "HRV"), value: ctx.hrv, unit: String(localized: "ms"),
                                usual: ctx.hrvUsual, color: ForgeWatchPalette.charge)
            }
            if ctx.rhr != nil || ctx.rhrUsual != nil {
                TodayRangeBlock(title: String(localized: "Resting HR"), value: ctx.rhr,
                                unit: String(localized: "bpm"), usual: ctx.rhrUsual, color: ForgeWatchPalette.heart)
            }
        }
    }
}

// MARK: - Effort

struct TodayEffortDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        let week = ctx.effortWeek
        TodayPage(DomainTheme.effort.productName) {
            TodayScoreHero(score: ctx.score(.effort), ctx: ctx)
            if !week.isEmpty {
                TodaySectionTitle(String(localized: "Last 7 days"))
                TodayWeekBars(bars: week.map { TodayWeekBars.Bar(id: $0.id, letter: $0.letter, value: $0.value) },
                              color: ForgeWatchPalette.effort)
                    .watchDimmable()
            }
        }
    }
}

// MARK: - Rest and last night

struct TodayRestDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        let night = ctx.stale ? nil : ctx.bundle?.sleepNight
        TodayPage(DomainTheme.rest.productName) {
            TodayScoreHero(score: ctx.score(.rest), ctx: ctx)
            if let sleep = ctx.sleep {
                TodayRow(label: String(localized: "Slept"), value: TodayFormat.duration(minutes: sleep.totalMin))
                if let need = sleep.needMin {
                    TodayRow(label: String(localized: "Need"), value: TodayFormat.duration(minutes: need),
                             color: ForgeWatchPalette.secondaryText)
                }
            }
            if let night, !night.segments.isEmpty {
                TodayHypnogram(segments: night.segments)
                    .frame(height: 56)
                    .watchDimmable()
                if let bed = night.bedtime, let wake = night.wake {
                    HStack {
                        Text(TodayFormat.time(bed))
                        Spacer()
                        Text(TodayFormat.time(wake))
                    }
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.tertiaryText)
                    .watchDimmable()
                }
            }
            if let sleep = ctx.sleep {
                stageRow("deep", sleep.deepMin)
                stageRow("rem", sleep.remMin)
                stageRow("light", sleep.lightMin)
                if let efficiency = sleep.efficiency {
                    TodayRow(label: String(localized: "Efficiency"),
                             value: "\(Int((efficiency <= 1 ? efficiency * 100 : efficiency).rounded())) %")
                }
            }
            if let debt = night?.debtMin, debt > 0 {
                TodayRow(label: String(localized: "Sleep debt"), value: TodayFormat.duration(minutes: debt),
                         color: ForgeWatchPalette.caution)
            }
            if ctx.sleep == nil && night == nil {
                TodayNoData(String(localized: "No night synced yet."))
            }
        }
    }

    @ViewBuilder private func stageRow(_ key: String, _ minutes: Double?) -> some View {
        if let minutes {
            HStack(spacing: 6) {
                Circle().fill(ForgeWatchPalette.sleepStage(key)).frame(width: 7, height: 7)
                TodayRow(label: TodayFormat.stageName(key), value: TodayFormat.duration(minutes: minutes))
            }
        }
    }
}

// MARK: - Stress

struct TodayStressDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Stress")) {
            WatchMetricHero(label: String(localized: "Now"), value: ctx.stressNow.map { StressTrace.formatLevel($0) },
                            unit: "/ 3", color: ForgeWatchPalette.stress,
                            placeholder: String(localized: "Needs more data"))
            if let trace = ctx.stressTrace {
                TodayTraceChart(trace: trace, color: ForgeWatchPalette.stress, yDomain: 0...StressTrace.domainMax,
                                threshold: StressTrace.highBandFloor, valueLabel: String(localized: "Stress"))
                    .frame(height: 90)
                    .watchDimmable()
                TodayNoData(String(localized: "Above the dashed line is high stress."))
            } else {
                TodayNoData(String(localized: "No stress scored today yet."))
            }
        }
    }
}

// MARK: - Heart rate

struct TodayHeartRateDetail: View {
    @Environment(WatchLink.self) private var link
    @Environment(WatchLiveHR.self) private var liveHR

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Heart rate")) {
            WatchMetricHero(label: String(localized: "Now"), value: liveHR.bpm.map { "\($0)" },
                            unit: String(localized: "bpm"), color: ForgeWatchPalette.heart,
                            placeholder: liveHR.denied ? String(localized: "HR unavailable") : "–")
            if let trace = ctx.hrTrace {
                TodayTraceChart(trace: trace, color: ForgeWatchPalette.heart, valueLabel: String(localized: "bpm"))
                    .frame(height: 90)
                    .watchDimmable()
                if let range = ctx.hrRange {
                    TodayRow(label: String(localized: "Today"), value: String(localized: "\(range.low)–\(range.high) bpm"))
                }
            } else {
                TodayNoData(String(localized: "No heart rate from the strap today yet."))
            }
        }
        .onAppear { liveHR.start() }
        .onDisappear { liveHR.stop() }
    }
}

// MARK: - Water

struct TodayWaterDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Water")) {
            WatchMetricHero(label: String(localized: "Today"), value: TodayFormat.whole(ctx.hydrationMl),
                            unit: String(localized: "ml"), color: ForgeWatchPalette.hydration, placeholder: "–")
            if let goal = ctx.hydrationGoalMl, goal > 0 {
                ProgressView(value: min(1, ctx.hydrationMl / goal))
                    .tint(ForgeWatchPalette.hydration)
                TodayCaption(String(localized: "of \(TodayFormat.whole(goal)) ml"))
            }
            ForEach(ctx.hydrationPresetsMl.prefix(3), id: \.self) { ml in
                Button {
                    if link.log(.hydration(ml: ml)) != nil {
                        WKInterfaceDevice.current().play(.success)
                    }
                } label: {
                    Label(String(localized: "Add \(TodayFormat.whole(ml)) ml"), systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.watchAction(ForgeWatchPalette.hydration))
            }
            if link.isWaitingForPhone { TodayWaitingLine() }
        }
    }
}

// MARK: - Caffeine

struct TodayCaffeineDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Caffeine")) {
            WatchMetricHero(label: String(localized: "Today"), value: TodayFormat.whole(ctx.caffeineMg),
                            unit: String(localized: "mg"), color: ForgeWatchPalette.caffeine, placeholder: "–")
            if let active = ctx.caffeine?.activeMg {
                TodayRow(label: String(localized: "Still active"), value: String(localized: "\(TodayFormat.whole(active)) mg"))
            }
            if let cutoff = ctx.caffeine?.cutoff {
                TodayRow(label: String(localized: "Cutoff"), value: TodayFormat.time(cutoff),
                         color: cutoff < ctx.now ? ForgeWatchPalette.caution : ForgeWatchPalette.primaryText)
            }
        }
    }
}

// MARK: - Momentum

struct TodayMomentumDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Momentum")) {
            if let m = ctx.momentum {
                WatchMetricHero(label: String(localized: "Momentum"), value: m.score.map { TodayFormat.whole($0) },
                                unit: nil, color: ForgeWatchPalette.positive,
                                placeholder: String(localized: "Needs more data"))
                if !m.headline.isEmpty {
                    Text(m.headline)
                        .font(ForgeWatchPalette.Font.label)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                }
                if let streak = m.streakDays, streak > 0 {
                    TodayRow(label: String(localized: "Streak"), value: String(localized: "\(streak) days"))
                }
            } else {
                TodayNoData(String(localized: "No data yet."))
            }
        }
    }
}

// MARK: - Goals

struct TodayGoalsDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Goals")) {
            if !ctx.dailyGoals.isEmpty {
                TodaySectionTitle(String(localized: "Today"))
                ForEach(ctx.dailyGoals) { daily in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Label(daily.name, systemImage: daily.symbol)
                                .font(ForgeWatchPalette.Font.label)
                                .foregroundStyle(ForgeWatchPalette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if daily.done {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(ForgeWatchPalette.positive)
                            }
                        }
                        ProgressView(value: min(1, max(0, daily.fraction))).tint(ForgeWatchPalette.positive)
                        TodayCaption("\(daily.value) \(daily.target)")
                    }
                }
            }
            if !ctx.goalList.isEmpty {
                if let week = ctx.goals?.weekLabel, !week.isEmpty { TodaySectionTitle(week) }
                ForEach(ctx.goalList) { goal in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Label(goal.name, systemImage: goal.symbol)
                                .font(ForgeWatchPalette.Font.label)
                                .foregroundStyle(ForgeWatchPalette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(goal.progress)
                                .font(ForgeWatchPalette.Font.label)
                                .foregroundStyle(ForgeWatchPalette.secondaryText)
                        }
                        ProgressView(value: min(1, max(0, goal.fraction)))
                            .tint(goal.needsAttention ? ForgeWatchPalette.caution : ForgeWatchPalette.positive)
                        TodayCaption("\(goal.stateWord) · \(goal.remaining)")
                    }
                }
            }
            if !ctx.showsGoals { TodayNoData(String(localized: "Set a goal in NOOP on your iPhone.")) }
        }
    }
}

// MARK: - Next session

struct TodayNextSessionDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Next session")) {
            if let s = ctx.nextSession {
                Image(systemName: s.symbol)
                    .font(.title2)
                    .foregroundStyle(ForgeWatchPalette.training)
                Text(s.title)
                    .font(ForgeWatchPalette.Font.value)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                if let at = s.at {
                    Text(TodayFormat.time(at))
                        .font(ForgeWatchPalette.Font.large)
                        .foregroundStyle(ForgeWatchPalette.primaryText)
                    Text(at, style: .relative)
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                        .watchDimmable()
                }
                TodayNoData(String(localized: "Start it from the Training page."))
            } else {
                TodayNoData(String(localized: "Nothing planned."))
            }
        }
    }
}

// MARK: - Energy

struct TodayEnergyDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Energy")) {
            if let e = ctx.energy {
                WatchMetricHero(label: String(localized: "Active"), value: e.activeKcal.map { TodayFormat.whole($0) },
                                unit: String(localized: "kcal"), color: ForgeWatchPalette.effort, placeholder: "–")
                if let total = e.totalKcal {
                    TodayRow(label: String(localized: "Total burned"), value: String(localized: "\(TodayFormat.whole(total)) kcal"))
                }
                if let intake = e.intakeKcal {
                    TodayRow(label: String(localized: "Eaten"), value: String(localized: "\(TodayFormat.whole(intake)) kcal"))
                }
            } else {
                TodayNoData(String(localized: "No data yet."))
            }
        }
    }
}

// MARK: - Cycle

struct TodayCycleDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Cycle")) {
            if let c = ctx.cycle {
                WatchMetricHero(label: String(localized: "Day of cycle"), value: c.dayOfCycle.map { "\($0)" },
                                unit: nil, color: ForgeWatchPalette.journal, placeholder: "–")
                if !c.phase.isEmpty {
                    TodayRow(label: String(localized: "Phase"), value: c.phase)
                }
            } else {
                TodayNoData(String(localized: "No data yet."))
            }
        }
    }
}

// MARK: - Strap

struct TodayStrapDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Strap")) {
            if let s = ctx.strap {
                WatchMetricHero(label: String(localized: "Battery"),
                                value: s.batteryPercent.map { "\(Int($0.rounded()))" }, unit: "%",
                                color: (s.batteryPercent ?? 100) < 20 ? ForgeWatchPalette.negative
                                                                      : ForgeWatchPalette.positive,
                                placeholder: "–")
                TodayRow(label: String(localized: "Connection"),
                         value: s.connected ? String(localized: "Connected") : String(localized: "Not connected"),
                         color: s.connected ? ForgeWatchPalette.positive : ForgeWatchPalette.secondaryText)
                if let alarm = s.nextAlarm {
                    TodayRow(label: String(localized: "Next alarm"), value: TodayFormat.time(alarm))
                }
            } else {
                TodayNoData(String(localized: "No data yet."))
            }
        }
    }
}

// MARK: - Vitals

struct TodayVitalsDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Vitals")) {
            if ctx.vitals.isEmpty { TodayNoData(String(localized: "No data yet.")) }
            ForEach(ctx.vitals) { vital in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Label(vital.name, systemImage: vital.symbol)
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(ForgeWatchPalette.breathe)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(vital.text)
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(vital.inRange == false ? ForgeWatchPalette.caution
                                                                    : ForgeWatchPalette.primaryText)
                    }
                    if let usual = vital.usual {
                        TodayBandBar(value: vital.value, usual: usual, color: ForgeWatchPalette.breathe)
                    }
                    if let inRange = vital.inRange {
                        TodayCaption(inRange ? String(localized: "In your usual range")
                                             : String(localized: "Outside your usual range"))
                    }
                }
                .padding(ForgeWatchPalette.Metrics.tilePadding)
                .background(ForgeWatchPalette.tile,
                            in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Weight

struct TodayWeightDetail: View {
    @Environment(WatchLink.self) private var link

    private struct Reading: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    var body: some View {
        let ctx = TodayContext(link: link)
        TodayPage(String(localized: "Weight")) {
            if let w = ctx.weight, let latest = w.latest {
                WatchMetricHero(label: String(localized: "Latest"),
                                value: latest.value.formatted(.number.precision(.fractionLength(1))),
                                unit: w.unit, color: ForgeWatchPalette.weight, placeholder: "–")
                let readings = w.readings.enumerated().compactMap { pair -> Reading? in
                    TodayFormat.date(dayKey: pair.element.day)
                        .map { Reading(id: pair.offset, date: $0, value: pair.element.value) }
                }
                if readings.count > 1 {
                    let values = readings.map(\.value)
                    let lo = (values.min() ?? 0) - 0.5
                    let hi = (values.max() ?? 0) + 0.5
                    Chart(readings) { r in
                        LineMark(x: .value(String(localized: "Day"), r.date), y: .value(w.unit, r.value))
                            .foregroundStyle(ForgeWatchPalette.weight)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value(String(localized: "Day"), r.date), y: .value(w.unit, r.value))
                            .foregroundStyle(ForgeWatchPalette.weight)
                            .symbolSize(12)
                    }
                    .chartYScale(domain: lo...hi)
                    .chartXAxis(.hidden)
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                            AxisValueLabel().foregroundStyle(ForgeWatchPalette.tertiaryText)
                        }
                    }
                    .frame(height: 80)
                    .watchDimmable()
                }
                if let change = w.change {
                    TodayRow(label: String(localized: "30 days"), value: "\(TodayFormat.signed(change)) \(w.unit)")
                }
            } else {
                TodayNoData(String(localized: "No data yet."))
            }
        }
    }
}

// MARK: - 7-day trend

struct TodayTrendDetail: View {
    @Environment(WatchLink.self) private var link

    var body: some View {
        let ctx = TodayContext(link: link)
        let days = Array(ctx.trend.suffix(7))
        TodayPage(String(localized: "7-day trend")) {
            if days.isEmpty { TodayNoData(String(localized: "No data yet.")) }
            row(DomainTheme.charge.productName, ForgeWatchPalette.charge, days.map(\.charge), days)
            row(DomainTheme.effort.productName, ForgeWatchPalette.effort, days.map(\.effort), days)
            row(DomainTheme.rest.productName, ForgeWatchPalette.rest, days.map(\.rest), days)
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ color: Color, _ values: [Double?],
                     _ days: [WatchStateBundle.TrendDay]) -> some View {
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(ForgeWatchPalette.Font.label)
                    .foregroundStyle(color)
                TodayWeekBars(bars: values.enumerated().map { i, v in
                    TodayWeekBars.Bar(id: i, letter: TodayFormat.weekday(days[i].day), value: v)
                }, color: color, height: 30)
            }
        }
    }
}
