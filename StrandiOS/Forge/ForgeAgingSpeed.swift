#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// How fast the body is ageing against the calendar, right under the age: one figure on a tick scale from −1.0× to
/// 3.0× with the calendar's 1.0× marked, the sentence for it and where six more months at this pace lead. The slow
/// side carries the area's green, the fast side its orange.
struct ForgeAgingSpeed: View {
    let pace: Double
    /// Where six more months at this pace lead; nil without one.
    let projected: Double?

    private var good: Bool { pace < 1 }
    private var tint: Color { good ? ForgeColor.charge : ForgeColor.effort }
    private var ink: Color { good ? ForgeColor.chargeInk : ForgeColor.effortInk }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("Aging speed").font(.system(.subheadline, weight: .semibold)).foregroundStyle(ForgeColor.secondary)
                Spacer()
                Text(HealthspanSection.paceState(pace).localizedCapitalized)
                    .font(.system(.footnote, weight: .semibold)).foregroundStyle(ink)
                    .padding(.horizontal, 10).frame(minHeight: 28)
                    .background(Capsule().fill(tint.opacity(ForgeOpacity.wash)))
            }
            Text(Self.paceText(pace)).font(ForgeFont.rounded(44, .light)).monospacedDigit().foregroundStyle(ink)
            scale
            HStack {
                Text(verbatim: Self.paceText(-1))
                Spacer()
                Text(verbatim: Self.paceText(1))
                Spacer()
                Text(verbatim: Self.paceText(3))
            }
            .font(ForgeFont.caption.monospacedDigit()).foregroundStyle(ForgeColor.tertiary)
            Text("1.0× is ageing in real time.").font(ForgeFont.caption).foregroundStyle(ForgeColor.tertiary)
            Text(ForgeAgeLessView.paceSentence(pace)).font(.system(.body, weight: .semibold)).foregroundStyle(ForgeColor.text)
                .fixedSize(horizontal: false, vertical: true)
            if let projected {
                Text("In 6 months: \(HealthspanSection.years(projected)) if the last 30 days continue")
                    .font(ForgeFont.body).foregroundStyle(ForgeColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .forgeCard(radius: ForgeRadius.card, padding: 16)
        .accessibilityElement(children: .combine)
    }

    private var scale: some View {
        GeometryReader { g in
            let w = g.size.width
            let x = (min(3, max(-1, pace)) + 1) / 4 * w
            Canvas { context, size in
                for i in 0...40 {
                    let tx = Double(i) / 40 * size.width
                    let major = i % 10 == 0
                    let h: CGFloat = major ? 22 : 14
                    let colour: Color = i < 20 ? ForgeColor.charge : i == 20 ? ForgeColor.tertiary : ForgeColor.effort
                    context.fill(Path(roundedRect: CGRect(x: tx - 1, y: size.height - h, width: 2, height: h), cornerRadius: 1),
                                 with: .color(colour.opacity(major ? 0.95 : 0.55)))
                }
                context.fill(Path(roundedRect: CGRect(x: x - 2, y: 0, width: 4, height: size.height), cornerRadius: 2),
                             with: .color(ForgeColor.text))
            }
        }
        .frame(height: 30)
    }

    static func paceText(_ v: Double) -> String { (v.formatted(.number.precision(.fractionLength(1))) + "×").replacingOccurrences(of: "-", with: "−") }
}
#endif
