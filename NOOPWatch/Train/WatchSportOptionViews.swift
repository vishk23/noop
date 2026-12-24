import SwiftUI
import StrandDesign
import WatchKit

// MARK: - The four corners of a workout page
//
// Top left the views, top right the goal, bottom right the alerts, bottom left the media page, as in
// Apple's Workout app. Each choice belongs to the one sport (`WatchSportOptionsStore`).

/// Which views the session shows.
struct WatchSportViewsSheet: View {
    let sport: WatchCardioSport
    private var store: WatchSportOptionsStore { .shared }

    var body: some View {
        let options = store.resolved(for: sport.id)
        List {
            Toggle("Heart rate zones", isOn: Binding(get: { options.showsZones },
                                                     set: { v in store.update(sport.id) { $0.showsZones = v } }))
            if sport.tracksDistance {
                Toggle("Pace and splits", isOn: Binding(get: { options.showsPace },
                                                        set: { v in store.update(sport.id) { $0.showsPace = v } }))
            }
            Text("Time, heart rate and energy are always on the first view.")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .listRowBackground(Color.clear)
        }
        .tint(ForgeWatchPalette.training)
        .navigationTitle(Text("Views"))
    }
}

/// An open session or a goal of time, distance or energy.
struct WatchSportGoalSheet: View {
    let sport: WatchCardioSport
    @Environment(\.dismiss) private var dismiss
    private var store: WatchSportOptionsStore { .shared }

    private var choices: [WatchWorkoutGoal] {
        var goals: [WatchWorkoutGoal] = [.open, .time(minutes: 15), .time(minutes: 30), .time(minutes: 45),
                                         .time(minutes: 60), .time(minutes: 90)]
        if sport.tracksDistance {
            let unit = WatchTrainFormat.metersPerUnit
            goals += [1, 3, 5, 10, 21.0975, 42.195].map { value in
                // Kilometre goals as they are run; mile goals in whole miles of the same list.
                .distance(meters: unit == 1000 ? value * 1000 : (value < 21 ? value * unit : value * 1000))
            }
        }
        goals += [100, 200, 300, 400, 600].map { .energy(kcal: $0) }
        return goals
    }

    var body: some View {
        let current = store.resolved(for: sport.id).goal
        List(choices, id: \.self) { goal in
            Button {
                store.update(sport.id) { $0.goal = goal }
                dismiss()
            } label: {
                HStack {
                    Label(goal.label, systemImage: goal.symbol)
                    Spacer()
                    if goal == current {
                        Image(systemName: "checkmark").foregroundStyle(ForgeWatchPalette.training)
                    }
                }
            }
        }
        .navigationTitle(Text("Goal"))
    }
}

/// Taps on the wrist during the session.
struct WatchSportAlertsSheet: View {
    let sport: WatchCardioSport
    @State private var voiceOn = WatchVoiceCoach.shared.isEnabled
    private var store: WatchSportOptionsStore { .shared }

    var body: some View {
        let options = store.resolved(for: sport.id)
        List {
            Toggle("Zone changes", isOn: Binding(get: { options.zoneAlerts },
                                                 set: { v in store.update(sport.id) { $0.zoneAlerts = v } }))
                .disabled(!options.showsZones)
            if sport.tracksDistance {
                Toggle("Splits", isOn: Binding(get: { options.splitAlerts },
                                               set: { v in store.update(sport.id) { $0.splitAlerts = v } }))
            }
            Toggle("Voice with headphones", isOn: $voiceOn)
                .onChange(of: voiceOn) { _, on in WatchVoiceCoach.shared.isEnabled = on }
            Text("A tap when the heart rate moves into another zone, and the time at every kilometre or mile.")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .listRowBackground(Color.clear)
        }
        .tint(ForgeWatchPalette.training)
        .navigationTitle(Text("Alerts"))
    }
}

/// The media corner: the Now Playing page in the session, on or off with one tap.
struct WatchSportMediaButton: View {
    let sport: WatchCardioSport
    private var store: WatchSportOptionsStore { .shared }

    var body: some View {
        let on = store.resolved(for: sport.id).showsMedia
        Button {
            store.update(sport.id) { $0.showsMedia = !on }
            WKInterfaceDevice.current().play(.click)
        } label: {
            WatchPickerSideButton(symbol: on ? "music.note" : "music.note.slash")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? Text("Media page on") : Text("Media page off"))
    }
}
