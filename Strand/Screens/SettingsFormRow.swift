import SwiftUI
import StrandDesign

/// A settings label and control that falls back to a vertical layout when the horizontal row no
/// longer fits, including long translations and larger accessibility text sizes.
struct FormRow<Control: View>: View {
    var icon: SettingsIcon? = nil
    let label: LocalizedStringKey
    var info: Text? = nil
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: NoopMetrics.space4) {
                labelView
                    .frame(maxWidth: .infinity, alignment: .leading)
                control.layoutPriority(1)
            }

            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                labelView
                control
                    // The new design keeps a control at the row's end, also when it drops under the name.
                    .frame(maxWidth: .infinity, alignment: NoopVisualStyle.skin == .forge ? .trailing : .leading)
            }
        }
        .frame(minHeight: SettingsRowFont.rowHeight)
    }

    @ViewBuilder
    private var labelView: some View {
        if NoopVisualStyle.skin == .forge {
            SettingsRowLabel(icon: icon, title: Text(label), info: info)
        } else {
            Text(label)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
        }
    }
}
