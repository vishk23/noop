import SwiftUI
import StrandDesign

// MARK: - Adding and removing sports

/// Every sport not on the list yet, as Apple's "Add Workout": a tap puts it on the list and goes back.
struct WatchAddWorkoutView: View {
    @Environment(WatchLink.self) private var link
    @Environment(\.dismiss) private var dismiss
    private var store: WatchSportListStore { .shared }

    var body: some View {
        let sports = store.addable(link)
        List {
            if sports.isEmpty {
                Text("Every sport is on your list.")
                    .font(ForgeWatchPalette.Font.caption)
                    .foregroundStyle(ForgeWatchPalette.secondaryText)
            }
            ForEach(sports) { sport in
                Button {
                    store.add(sport, link: link)
                    dismiss()
                } label: {
                    WatchSportRow(sport: sport)
                }
            }
        }
        .navigationTitle(Text("Add workout"))
    }
}

/// The listed sports; swipe one away to take it off the list.
struct WatchEditWorkoutsView: View {
    @Environment(WatchLink.self) private var link
    private var store: WatchSportListStore { .shared }

    var body: some View {
        let sports = store.sports(link)
        List {
            ForEach(sports) { sport in
                WatchSportRow(sport: sport)
                    .swipeActions {
                        Button(role: .destructive) {
                            store.remove(sport, link: link)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
            }
            Text("Swipe left to remove a workout.")
                .font(ForgeWatchPalette.Font.caption)
                .foregroundStyle(ForgeWatchPalette.secondaryText)
                .listRowBackground(Color.clear)
        }
        .navigationTitle(Text("Edit workouts"))
    }
}

/// A sport in a list: its symbol in a lit disc and its name.
struct WatchSportRow: View {
    let sport: WatchCardioSport

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: sport.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(ForgeWatchPalette.effort)
                .frame(width: 32, height: 32)
                .background(ForgeWatchPalette.effort.opacity(0.2), in: Circle())
            Text(sport.name)
                .font(ForgeWatchPalette.Font.label)
                .foregroundStyle(ForgeWatchPalette.primaryText)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}
