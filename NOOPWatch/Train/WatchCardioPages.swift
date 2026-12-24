import SwiftUI
import StrandDesign
import StrandWatchLink

// MARK: - Cardio views beyond the main numbers
//
// Apple's Workout app keeps one view per question and lets the crown move between them. NOOP does the
// same on the middle page of a cardio session: the main numbers, then the heart-rate zones (when the
// wearer wants them and the phone has sent zones), then pace and splits (sports with a distance).

extension WatchLink {
    /// How workouts run, as set on the phone; the defaults until the phone has sent any.
    var workoutSettings: WatchWorkoutSettings { bundle?.workoutSettings ?? .standard }

    /// The zones from the phone's profile, sorted; empty without them.
    var heartRateZones: [WatchStateBundle.Zone] {
        (bundle?.profile?.zones ?? []).sorted { $0.index < $1.index }
    }
}

/// The middle page of a cardio session: the views stacked, the crown moves between them.
struct WatchCardioViewsPage: View {
    @Environment(WatchWorkoutSession.self) private var workout
    @Environment(WatchLink.self) private var link
    @State private var view = 0

    var body: some View {
        let showsZones = workout.options.showsZones && !link.heartRateZones.isEmpty
        let showsPace = workout.descriptor?.tracksDistance == true && workout.options.showsPace
        if !showsZones && !showsPace {
            WatchCardioMetricsPage()
        } else {
            TabView(selection: $view) {
                WatchCardioMetricsPage().tag(0)
                if showsZones { WatchZonesPage().tag(1) }
                if showsPace { WatchPacePage().tag(2) }
            }
            .tabViewStyle(.verticalPage)
        }
    }
}

// MARK: Zones

/// The current heart rate in its zone colour, the five zones as a bar with the current one raised, and
/// the time spent in it.
struct WatchZonesPage: View {
    @Environment(WatchWorkoutSession.self) private var workout
    @Environment(WatchLink.self) private var link

    var body: some View {
        let zones = link.heartRateZones
        let color = workout.zone.map(ForgeWatchPalette.zone) ?? ForgeWatchPalette.heart
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(workout.bpm.map(String.init) ?? "–")
                    .font(ForgeWatchPalette.Font.hero)
                    .foregroundStyle(ForgeWatchPalette.primaryText)
                    .contentTransition(.numericText())
                WatchBeatingHeart(bpm: workout.bpm, color: color)
                    .font(ForgeWatchPalette.Font.unit)
            }
            Text(workout.zone.map { String(localized: "Zone \($0)") } ?? String(localized: "Below zones"))
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(color)
            WatchZoneBar(zones: zones, current: workout.zone)
                .frame(height: 22)
            if let zone = workout.zone {
                let seconds = workout.zoneSeconds[zone] ?? 0
                Text(String(localized: "\(WatchTrainFormat.clock(seconds)) in zone"))
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
                    .monospacedDigit()
                    .watchDimmable(hides: true)
            }
            if let range = zones.first(where: { $0.index == workout.zone }) {
                HStack(spacing: 3) {
                    Text(verbatim: "\(range.lowerBpm)–\(range.upperBpm)")
                    Text("bpm")
                }
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.tertiaryText)
                .watchDimmable(hides: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scenePadding(.horizontal)
        .watchZoneBackdrop(workout.zone)
        .accessibilityElement(children: .combine)
    }
}

/// The zones side by side, each in its colour; the current one full height and bright, the others low
/// and dim.
struct WatchZoneBar: View {
    let zones: [WatchStateBundle.Zone]
    let current: Int?

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(zones, id: \.index) { zone in
                let on = zone.index == current
                VStack(spacing: 2) {
                    Capsule()
                        .fill(ForgeWatchPalette.zone(zone.index).opacity(on ? 1 : 0.35))
                        .frame(height: on ? 12 : 6)
                    Text(verbatim: "\(zone.index)")
                        .font(ForgeWatchPalette.Font.caption.weight(on ? .bold : .regular))
                        .foregroundStyle(on ? ForgeWatchPalette.primaryText : ForgeWatchPalette.tertiaryText)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.snappy, value: current)
        .accessibilityHidden(true)
    }
}

// MARK: Pace and splits

/// The pace now, the average, and the splits so far, newest first.
struct WatchPacePage: View {
    @Environment(WatchWorkoutSession.self) private var workout

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let elapsed = workout.liveElapsed()
            ScrollView {
                VStack(spacing: 6) {
                    VStack(spacing: 0) {
                        Text(WatchTrainFormat.pace(secondsPerUnit: workout.currentPace) ?? "–")
                            .font(ForgeWatchPalette.Font.hero)
                            .foregroundStyle(ForgeWatchPalette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(String(localized: "Current pace \(WatchTrainFormat.paceUnit)"))
                            .font(ForgeWatchPalette.Font.label)
                            .foregroundStyle(ForgeWatchPalette.effort)
                    }
                    HStack {
                        Text("Average")
                            .foregroundStyle(ForgeWatchPalette.secondaryText)
                        Spacer(minLength: 4)
                        Text(WatchTrainFormat.pace(elapsed: elapsed, meters: workout.distanceMeters) ?? "–")
                            .foregroundStyle(ForgeWatchPalette.primaryText)
                            .monospacedDigit()
                    }
                    .font(ForgeWatchPalette.Font.label)
                    .watchDimmable(hides: true)
                    if !workout.splits.isEmpty {
                        WatchSplitRows(splits: workout.splits.reversed())
                            .watchDimmable(hides: true)
                    }
                }
                .scenePadding(.horizontal)
            }
        }
        .watchZoneBackdrop(workout.zone)
    }
}

/// Splits as rows: the unit number on the left, its time on the right, the fastest in the training
/// colour.
struct WatchSplitRows: View {
    let splits: [WatchSplit]

    var body: some View {
        let fastest = splits.min { $0.duration < $1.duration }?.index
        VStack(spacing: 0) {
            ForEach(splits) { split in
                HStack {
                    Text(verbatim: "\(split.index) \(WatchTrainFormat.distanceUnit)")
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                    Spacer(minLength: 4)
                    Text(WatchTrainFormat.pace(secondsPerUnit: split.duration) ?? WatchTrainFormat.clock(split.duration))
                        .foregroundStyle(split.index == fastest && splits.count > 1
                                         ? ForgeWatchPalette.training : ForgeWatchPalette.primaryText)
                        .monospacedDigit()
                }
                .font(ForgeWatchPalette.Font.label)
                .padding(.vertical, 5)
                if split.id != splits.last?.id {
                    Rectangle().fill(ForgeWatchPalette.hairline).frame(height: 0.5)
                }
            }
        }
        .padding(.horizontal, ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile,
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }
}

/// The card shown for a few seconds when a kilometre (or mile) is done.
struct WatchSplitCard: View {
    let split: WatchSplit

    var body: some View {
        VStack(spacing: 2) {
            Text(String(localized: "Split \(split.index)"))
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.effort)
            Text(WatchTrainFormat.clock(split.duration))
                .font(ForgeWatchPalette.Font.hero)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .monospacedDigit()
            Text(verbatim: "\(WatchTrainFormat.pace(secondsPerUnit: split.duration) ?? "–") \(WatchTrainFormat.paceUnit)")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ForgeWatchPalette.canvas.opacity(0.92).ignoresSafeArea())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Summary parts

/// Time in each zone after a workout: a bar per zone, as long as its share of the time.
struct WatchZoneSummary: View {
    let zones: [WatchStateBundle.Zone]
    let seconds: [Int: TimeInterval]

    var body: some View {
        let total = max(1, seconds.values.reduce(0, +))
        VStack(alignment: .leading, spacing: 6) {
            Label("Heart rate zones", systemImage: "heart.fill")
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.heart)
            ForEach(zones, id: \.index) { zone in
                let time = seconds[zone.index] ?? 0
                HStack(spacing: 6) {
                    Text(verbatim: "\(zone.index)")
                        .font(ForgeWatchPalette.Font.caption.weight(.bold))
                        .foregroundStyle(ForgeWatchPalette.zone(zone.index))
                        .frame(width: 10)
                    GeometryReader { geo in
                        Capsule()
                            .fill(ForgeWatchPalette.zone(zone.index))
                            .frame(width: max(4, geo.size.width * time / total))
                    }
                    .frame(height: 8)
                    Text(WatchTrainFormat.clock(time))
                        .font(ForgeWatchPalette.Font.caption)
                        .foregroundStyle(ForgeWatchPalette.secondaryText)
                        .monospacedDigit()
                        .frame(minWidth: 34, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "Zone \(zone.index)"))
                .accessibilityValue(WatchTrainFormat.clock(time))
            }
        }
        .padding(ForgeWatchPalette.Metrics.tilePadding)
        .background(ForgeWatchPalette.tile,
                    in: RoundedRectangle(cornerRadius: ForgeWatchPalette.Metrics.tileCorner, style: .continuous))
    }
}
