import SwiftUI
import StrandDesign

/// A Settings switch with what it does right under it, in grey: what it costs or saves, and what is lost
/// with it off. The line follows the switch, so it always describes the state the wearer sees. The info
/// symbol stays for the longer explanation.
///
/// Used where the effect is the reason to touch the switch at all (the strap's recording and battery
/// switches); a row whose name says it all keeps the plain `SettingsToggleRow`.
struct SettingsEffectToggleRow: View {
    var icon: SettingsIcon? = nil
    let title: LocalizedStringKey
    var info: Text? = nil
    @Binding var isOn: Bool
    /// The line while the switch is on, and while it is off.
    let effectOn: Text
    let effectOff: Text

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            SettingsToggleRow(icon: icon, title: title, info: info, isOn: $isOn)
                // VoiceOver hears the effect as the switch's hint, with the control it belongs to.
                .accessibilityHint(isOn ? effectOn : effectOff)
            (isOn ? effectOn : effectOff)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Under the name, not under the tile, so the line reads as part of the switch it describes.
                .padding(.leading, icon == nil ? 0 : SettingsListMetrics.separatorInset)
                .padding(.trailing, NoopMetrics.space2)
                .accessibilityHidden(true)
        }
    }
}
