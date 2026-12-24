#if os(iOS)
import SwiftUI
import StrandDesign
import StrandTraining

// The fixed sessions of the week card (ui-brief.md §6): what the wearer does anyway at a set day, a team practice, a
// class, a club run. The plan builds around them and shows them on the board. The played days of a sport goal are
// fixed sessions too; they are set in that goal's details and only listed here.
//
// Analysis migration required: no.

struct StudioFixedSessionsSheet: View {
    @Binding var availability: StudioAvailability
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var family = PlannedDay.Family.other
    @State private var weekday = TrainingWeekday.tuesday
    @State private var minutes = 60
    @State private var hard = false

    private static let families = StudioFixedSessionsLogic.families

    var body: some View {
        NavigationStack {
            Form {
                if !availability.fixed.isEmpty {
                    Section(String(localized: "In your week")) {
                        ForEach(availability.fixed, id: \.id) { session in
                            row(session)
                                .deleteDisabled(!StudioFixedSessionsLogic.deletable(session))
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { availability.fixed[$0].id }
                            StudioFixedSessionsLogic.delete(ids, from: &availability)
                        }
                    }
                    .listRowBackground(ForgeColor.card)
                }
                Section {
                    TextField(String(localized: "Name, for example team practice"), text: $title)
                    Picker(String(localized: "Kind"), selection: $family) {
                        ForEach(Self.families, id: \.self) { Text(StudioKind.name($0)).tag($0) }
                    }
                    Picker(String(localized: "Day"), selection: $weekday) {
                        ForEach(TrainingWeekday.allCases, id: \.self) { Text(StudioWeekdayText.name($0)).tag($0) }
                    }
                    Stepper(value: $minutes, in: StudioFixedSessionsLogic.minutesRange, step: StudioFixedSessionsLogic.minutesStep) {
                        Text(String(localized: "\(minutes) min")).monospacedDigit()
                    }
                    Toggle(String(localized: "It is hard work"), isOn: $hard)
                    Button(String(localized: "Add to my week"), action: add)
                        .disabled(!StudioFixedSessionsLogic.canAdd(title))
                } header: {
                    Text(String(localized: "Add a fixed session"))
                } footer: {
                    Text(String(localized: "The plan builds around these and keeps hard days apart. The days of a sport goal are set in its details."))
                }
                .listRowBackground(ForgeColor.card)
            }
            .scrollContentBackground(.hidden)
            .background(ForgeColor.canvas.ignoresSafeArea())
            .navigationTitle(String(localized: "Fixed sessions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(ForgeColor.trainingAccent)
    }

    private func row(_ session: StudioSession) -> some View {
        HStack(spacing: 12) {
            ForgeSymbolTile(symbol: StudioKind.symbol(session.family), tint: StudioKind.tint(session.family).color, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.system(.callout, weight: .semibold)).foregroundStyle(ForgeColor.text)
                Text(verbatim: StudioWeekdayText.name(session.weekday) + " · " + String(localized: "\(session.minutes) min"))
                    .font(.system(.footnote)).foregroundStyle(ForgeColor.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func add() {
        StudioFixedSessionsLogic.add(title: title, family: family, weekday: weekday, minutes: minutes, hard: hard,
                                     to: &availability)
        title = ""
        hard = false
    }
}
#endif
