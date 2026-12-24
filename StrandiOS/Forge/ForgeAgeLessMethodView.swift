#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// "How this is figured": which measures AgeLess reads right now, and what the number is not. Everything on it
/// comes from the newest stored week; nothing here is computed again.
struct ForgeAgeLessMethodView: View {
    let snapshot: HealthspanSnapshot

    var body: some View {
        let week = snapshot.latest
        let all = HealthspanEngine.Component.allCases
        let reading = all.filter { week.inputs.value($0) != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("It is a model, and you should know what it is made of.")
                    .font(ForgeFont.rounded(24, .semibold)).foregroundStyle(ForgeColor.text)
                ForgeGroup {
                    ForEach(Array(all.enumerated()), id: \.offset) { _, c in
                        let has = week.inputs.value(c) != nil
                        let thin = HealthspanSection.isThin(c, week: week, today: snapshot.today)
                        HStack {
                            Text(HealthspanSection.componentName(c)).font(ForgeFont.body).foregroundStyle(ForgeColor.text)
                            Spacer()
                            Text(has ? (thin ? String(localized: "Partial") : String(localized: "Reading")) : String(localized: "Missing"))
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(has ? (thin ? ForgeColor.effortInk : ForgeColor.chargeInk) : ForgeColor.secondary)
                                .padding(.horizontal, 10).frame(minHeight: 28)
                                .background(Capsule().fill((has ? (thin ? ForgeColor.effort : ForgeColor.charge) : ForgeColor.fill)
                                    .opacity(has ? ForgeOpacity.wash : 1)))
                        }
                        .padding(.horizontal, 16).frame(minHeight: 52)
                    }
                }
                Text("\(reading.count) of \(all.count) measures are reading. A missing one is left out, never guessed.")
                    .font(ForgeFont.body).foregroundStyle(ForgeColor.secondary).padding(.horizontal, 4)
                VStack(alignment: .leading, spacing: 10) {
                    Text("What it is not").font(.system(.subheadline, weight: .semibold)).foregroundStyle(ForgeColor.secondary)
                    bullet(String(localized: "Not a prediction about you. It compares your recent weeks with people of your age and sex."))
                    bullet(String(localized: "Not a diagnosis, and not a screen for anything. A good number does not rule anything out."))
                    bullet(String(localized: "Not blood work. Signals from the wrist cannot see your cholesterol, and this does not pretend to."))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .forgeCard(radius: ForgeRadius.card, padding: 16)
                Text("Everything on this page was computed on this phone. Nothing was sent anywhere to produce it.")
                    .font(ForgeFont.caption).foregroundStyle(ForgeColor.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
        }
        .background(ForgeBackground(tab: .health))
        .forgeDetailBar(title: String(localized: "How this is figured"), showsTitle: true)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(ForgeColor.tertiary).frame(width: 5, height: 5)
            Text(text).font(ForgeFont.body).foregroundStyle(ForgeColor.text)
        }
    }
}
#endif
