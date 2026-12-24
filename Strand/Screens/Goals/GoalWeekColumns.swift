import SwiftUI
import StrandDesign
import StrandAnalytics

/// A week goal's seven days at the head of its page (design round 2026-12-05). Each day says what really
/// happened on it:
/// - a workout goal stacks the day's sessions, one block per workout, each as tall as it ran and with its own
///   sport symbol, so two short sessions never read as one long one;
/// - a goal that counts days over a threshold (nights of 7.5 h, 9,000 steps) draws the day's own reading
///   against a dashed target line, so a missed day still shows how close it came;
/// - any other count goal draws the day's amount against the week's busiest day.
/// Today is outlined while nothing counted yet, the days ahead are dashed.
struct GoalWeekColumns: View {
    struct Segment: Identifiable {
        let id: String
        let symbol: String
        let minutes: Double
        let kind: Kind
    }

    /// A session's kind, coloured as on the Training Load page: strength, cardio, anything else in the goal's colour.
    enum Kind: CaseIterable {
        case strength, cardio, other

        init(sport: String) {
            switch EnergyWorkoutKind.forSport(sport) {
            case .resistance: self = .strength
            case .endurance: self = .cardio
            case .other: self = .other
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .strength: return "Strength"
            case .cardio: return "Cardio"
            case .other: return "Other"
            }
        }
    }

    struct Column: Identifiable {
        let id: String
        let state: DayDotStrip.DayState
        let label: String
        /// Workout goals: the counted sessions, oldest at the bottom.
        var segments: [Segment] = []
        /// Threshold goals: the day's reading. Other count goals: the day's amount.
        var reading: Double? = nil
        /// The reading as printed over the column.
        var readingText: String? = nil
        /// The day as VoiceOver reads it ("Tuesday: 2 workouts", "Monday: 6.8 h").
        var spoken: String = ""
    }

    enum Scale {
        /// Stacked workouts, against the longest training day (at least an hour).
        case minutes(top: Double)
        /// A reading against its threshold line.
        case threshold(Double, top: Double)
        /// An amount against the busiest day.
        case amount(top: Double)
    }

    let columns: [Column]
    let scale: Scale
    let tint: Color
    var height: CGFloat = 132

    private let stub: CGFloat = 8
    private let gap: CGFloat = 2
    private let minSegment: CGFloat = 26

    var body: some View {
        VStack(spacing: NoopMetrics.space1) {
            ZStack(alignment: .bottom) {
                // Behind the bars: a night that passed covers the line, one that fell short shows it.
                thresholdLine
                HStack(alignment: .bottom, spacing: NoopMetrics.space2) {
                    ForEach(columns) { column in
                        dayView(column)
                            .frame(maxWidth: .infinity)
                            .frame(height: height, alignment: .bottom)
                    }
                }
            }
            HStack(spacing: NoopMetrics.space2) {
                ForEach(columns) { column in
                    Text(column.label)
                        .font(StrandFont.caption)
                        .foregroundStyle(column.state == .today || column.state == .todayMet
                                         ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        // One element for the week: the columns are drawn, the sentence is what VoiceOver reads.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(columns.map(\.spoken).filter { !$0.isEmpty }.joined(separator: ", ")))
        if kindsShown.count > 1 {
            legend
            if case .minutes = scale {
                Text("Height shows how long each session ran.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Kinds

    private func color(_ kind: Kind) -> Color {
        switch kind {
        case .strength: return StrandPalette.strengthColor
        case .cardio: return StrandPalette.cardioColor
        case .other: return tint
        }
    }

    /// The kinds this week actually holds, in a fixed order; a key only when there is more than one.
    private var kindsShown: [Kind] {
        let present = Set(columns.flatMap { $0.segments.map(\.kind) })
        return Kind.allCases.filter(present.contains)
    }

    private var legend: some View {
        HStack(spacing: NoopMetrics.space4) {
            ForEach(kindsShown, id: \.self) { kind in
                HStack(spacing: NoopMetrics.space1) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color(kind)).frame(width: 10, height: 10)
                    Text(kind.title).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Threshold

    /// The target as one dashed line across the week, at the reading the goal asks for.
    @ViewBuilder
    private var thresholdLine: some View {
        if case let .threshold(line, top) = scale, top > 0 {
            Rectangle()
                .stroke(StrandPalette.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(height: 1)
                .padding(.bottom, barArea * CGFloat(line / top))
                .allowsHitTesting(false)
        }
    }

    /// The column height left once the printed reading above a bar has its row.
    private var barArea: CGFloat {
        height
    }


    // MARK: Columns

    @ViewBuilder
    private func dayView(_ column: Column) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        switch column.state {
        case .future:
            shape.strokeBorder(StrandPalette.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(height: barArea * 0.35)
        case .rest:
            shape.fill(StrandPalette.surfaceInset).frame(height: stub)
        default:
            switch scale {
            case .minutes(let top): stack(column, top: top)
            case .threshold(let line, let top): readingBar(column, line: line, top: top)
            case .amount(let top): readingBar(column, line: nil, top: top)
            }
        }
    }

    /// A workout day: one block per session, as tall as it ran.
    @ViewBuilder
    private func stack(_ column: Column, top: Double) -> some View {
        if column.segments.isEmpty {
            emptyDay(column)
        } else {
            VStack(spacing: gap) {
                ForEach(column.segments.reversed()) { segment in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color(segment.kind))
                        .frame(height: segmentHeight(segment, column: column, top: top))
                        .overlay {
                            Image(systemName: segment.symbol)
                                .font(StrandFont.caption.weight(.semibold))
                                .foregroundStyle(StrandPalette.onDarkPrimary)
                        }
                }
            }
        }
    }

    /// A session's share of the column, never below what its symbol needs; a stacked day that would run over
    /// the column is scaled down as a whole.
    private func segmentHeight(_ segment: Segment, column: Column, top: Double) -> CGFloat {
        let gaps = gap * CGFloat(max(0, column.segments.count - 1))
        let raw = column.segments.map { max(minSegment, height * CGFloat($0.minutes / max(top, 1))) }
        let total = raw.reduce(0, +) + gaps
        let own = max(minSegment, height * CGFloat(segment.minutes / max(top, 1)))
        return total > height ? max(minSegment * 0.8, own * (height - gaps) / max(total - gaps, 1)) : own
    }

    /// A threshold day: the reading as a bar, full colour once it passed the line, faint below it.
    @ViewBuilder
    private func readingBar(_ column: Column, line: Double?, top: Double) -> some View {
        if let reading = column.reading, reading > 0, top > 0 {
            let passed = line.map { reading >= $0 } ?? true
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(passed ? tint : tint.opacity(0.28))
                .overlay {
                    if column.state == .today || column.state == .todayMet {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tint, lineWidth: 1.5)
                    }
                }
                .overlay(alignment: .top) {
                    // The reading sits inside its bar, clear of the target line above.
                    if let text = column.readingText {
                        Text(text)
                            .font(StrandFont.number(11, weight: .semibold))
                            .foregroundStyle(passed ? StrandPalette.onDarkPrimary : StrandPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, NoopMetrics.spaceHalf)
                            .padding(.top, NoopMetrics.space2)
                    }
                }
                .frame(height: max(stub, barArea * CGFloat(min(1, reading / top))))
        } else {
            emptyDay(column)
        }
    }

    /// Nothing on the day: today waits as an outline, a past day is a low grey stub.
    @ViewBuilder
    private func emptyDay(_ column: Column) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        switch column.state {
        case .today, .todayMet:
            shape.strokeBorder(tint, lineWidth: 1.5).frame(height: barArea * 0.35)
        case .noData:
            shape.fill(StrandPalette.surfaceInset).frame(height: stub)
        default:
            shape.fill(StrandPalette.textTertiary.opacity(0.35)).frame(height: stub)
        }
    }
}

extension PeriodGoalSnapshot {
    /// The week as columns, from the same day states as the dot strip: one source for both.
    func weekColumns() -> (columns: [GoalWeekColumns.Column], scale: GoalWeekColumns.Scale) {
        let dots = dayDots()
        if goal.metric.isWorkoutBased {
            let byDay = Dictionary(grouping: counted, by: \.day)
            let columns = dots.map { dot in
                let sessions = (byDay[dot.id] ?? []).sorted { ($0.startTs ?? 0) < ($1.startTs ?? 0) }
                return GoalWeekColumns.Column(
                    id: dot.id, state: dot.state, label: dot.label,
                    segments: sessions.map { .init(id: $0.id, symbol: sportSymbol($0.title), minutes: $0.minutes ?? 30,
                                             kind: .init(sport: $0.title)) },
                    spoken: spoken(dot, sessions.isEmpty ? nil
                                   : GoalFormat.amount(Double(sessions.count), goal.metric)))
            }
            let longest = columns.map { $0.segments.reduce(0) { $0 + $1.minutes } }.max() ?? 0
            return (columns, .minutes(top: max(60, longest)))
        }
        if goal.metric.aggregation == .hitDays, let line = goal.threshold ?? defaultThreshold,
           dayReadings.contains(where: { $0 != nil }) {
            let readings = dayReadings
            let columns = dots.enumerated().map { index, dot in
                let reading = readings[safe: index] ?? nil
                return GoalWeekColumns.Column(id: dot.id, state: dot.state, label: dot.label,
                                              reading: reading, readingText: reading.map(readingText),
                                              spoken: spoken(dot, reading.map(readingText)))
            }
            let top = max(readings.compactMap { $0 }.max() ?? 0, line) * 1.08
            return (columns, .threshold(line, top: top))
        }
        let values = dayValues
        let columns = dots.enumerated().map { index, dot in
            let value = values[safe: index] ?? nil
            let text = value.flatMap { $0 > 0 ? GoalFormat.number($0, goal.metric) : nil }
            return GoalWeekColumns.Column(id: dot.id, state: dot.state, label: dot.label, reading: value,
                                          readingText: text,
                                          spoken: spoken(dot, value.flatMap { $0 > 0 ? GoalFormat.amount($0, goal.metric) : nil }))
        }
        let top = values.compactMap { $0 }.max() ?? 0
        return (columns, .amount(top: max(top, 1)))
    }

    /// A day for VoiceOver: its full weekday and what it holds; days still ahead stay silent.
    private func spoken(_ dot: DayDotStrip.Day, _ content: String?) -> String {
        guard dot.state != .future,
              let date = PeriodGoalTracker.date(dot.id, calendar: TrainingPreferences.weekCalendar) else { return "" }
        let day = date.formatted(.dateTime.weekday(.wide))
        return "\(day): \(content ?? "–")"
    }

    /// The threshold a day-based goal uses when the wearer never set one (the tracker's own defaults).
    private var defaultThreshold: Double? {
        switch goal.metric {
        case .sleepNights: return 7
        case .stepDays: return 8_000
        default: return nil
        }
    }

    /// A reading as it sits over its column: hours with one decimal, steps in their short form.
    private func readingText(_ value: Double) -> String {
        switch goal.metric {
        case .sleepNights:
            return Measurement(value: value, unit: UnitDuration.hours)
                .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(1))))
        case .stepDays:
            return Int(value).formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        default:
            return GoalFormat.number(value, goal.metric)
        }
    }
}
