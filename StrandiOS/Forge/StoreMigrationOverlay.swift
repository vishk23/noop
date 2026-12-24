import SwiftUI
import UIKit
import WhoopStore

/// The screen over the app while the store migrates a long way (the first launch after an update that copies the
/// raw streams, about ten minutes on a phone): how far it has come in percent, that it happens once, and that the
/// screen stays awake meanwhile, since a locked phone suspends the app and the run starts over at its last step.
///
/// Watches `StoreMigrationStatus` twice a second until the first store open of this process has finished, then
/// stops watching for good. A short migration never shows (`worthShowing`).
struct StoreMigrationOverlay: View {
    @State private var progress = StoreMigrationStatus.current
    @State private var now = Date()

    var body: some View {
        ZStack {
            if progress.worthShowing {
                StoreMigrationScreen(percent: progress.percent(now: now), fraction: progress.fraction(now: now))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: progress.worthShowing)
        .task {
            while !Task.isCancelled {
                progress = StoreMigrationStatus.current
                now = Date()
                if progress.settled && !progress.migrating { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            progress = StoreMigrationStatus.current
        }
        .onChange(of: progress.worthShowing) { _, showing in
            UIApplication.shared.isIdleTimerDisabled = showing
        }
    }
}

private struct StoreMigrationScreen: View {
    let percent: Int
    let fraction: Double

    var body: some View {
        ZStack {
            ForgeColor.canvas.ignoresSafeArea()
            VStack(spacing: 20) {
                ZStack {
                    Circle().stroke(ForgeColor.fill, lineWidth: 10)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(ForgeColor.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.5), value: fraction)
                    Text(verbatim: "\(percent) %")
                        .font(ForgeFont.rounded(34, .bold))
                        .monospacedDigit()
                        .foregroundStyle(ForgeColor.text)
                }
                .frame(width: 150, height: 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Updating your data"))
                .accessibilityValue(Text(verbatim: "\(percent) %"))

                VStack(spacing: 10) {
                    Text("Updating your data")
                        .font(ForgeFont.headerTitle)
                        .foregroundStyle(ForgeColor.text)
                    Text("NOOP is moving your history into a more compact format. This happens once and takes a few minutes.")
                        .font(ForgeFont.body)
                        .foregroundStyle(ForgeColor.secondary)
                        .multilineTextAlignment(.center)
                    Text("Keep NOOP open, ideally on the charger. The screen stays on until it is done.")
                        .font(ForgeFont.body)
                        .foregroundStyle(ForgeColor.secondary)
                        .multilineTextAlignment(.center)
                }
                Label("If it is interrupted, nothing is lost. NOOP continues the next time it opens.",
                      systemImage: "checkmark.shield")
                    .font(ForgeFont.caption)
                    .foregroundStyle(ForgeColor.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: 460)
        }
    }
}
