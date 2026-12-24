import SwiftUI
import StrandDesign

/// The workout canvas tinted in the heart-rate zone's colour, strongest at the top, so the zone reads
/// from across the room without looking at a number. Black while no zone is known; fainter on the
/// dimmed always-on screen.
struct WatchZoneBackdrop: ViewModifier {
    let zone: Int?
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                ForgeWatchPalette.canvas
                if let zone {
                    let color = ForgeWatchPalette.zone(zone)
                    LinearGradient(colors: [color.opacity(isLuminanceReduced ? 0.2 : 0.45),
                                            color.opacity(isLuminanceReduced ? 0.05 : 0.12)],
                                   startPoint: .top, endPoint: .bottom)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: zone)
            .ignoresSafeArea()
        }
    }
}

extension View {
    /// The canvas for a live workout page: black, tinted by the heart-rate zone.
    func watchZoneBackdrop(_ zone: Int?) -> some View { modifier(WatchZoneBackdrop(zone: zone)) }
}

/// One dot per set of the shown exercise: green and filled once done, ringed while it is the one on the
/// card. Working sets carry their number, the others a letter (W warm-up, D drop set, R rest-pause).
struct WatchSetDots: View {
    let marks: [WatchStrengthSessionModel.SetMark]
    let current: Int?
    /// How many dots show at once. With more sets the row slides along so the current set stays in view,
    /// the done ones moving out to the left.
    var visible = 6

    private static let dot: CGFloat = 18
    private static let gap: CGFloat = 4

    var body: some View {
        let overflow = marks.count > visible
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Self.gap) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { index, mark in
                        dot(mark, current: index == current).id(index)
                    }
                }
            }
            .scrollDisabled(true)
            .frame(width: overflow ? CGFloat(visible) * Self.dot + CGFloat(visible - 1) * Self.gap : nil)
            // A soft edge where earlier or later sets are out of view.
            .mask {
                if overflow {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                           .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                } else {
                    Rectangle()
                }
            }
            .onAppear { slide(proxy, animated: false) }
            .onChange(of: current) { _, _ in slide(proxy, animated: true) }
        }
        .fixedSize(horizontal: !overflow, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(marks.filter(\.done).count) of \(marks.count) sets done"))
    }

    /// Keeps the current set one dot from the right edge, so the next one is in view too.
    private func slide(_ proxy: ScrollViewProxy, animated: Bool) {
        guard marks.count > visible, let current else { return }
        let target = min(marks.count - 1, current + 1)
        if animated {
            withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(target, anchor: .trailing) }
        } else {
            proxy.scrollTo(target, anchor: .trailing)
        }
    }

    private func dot(_ mark: WatchStrengthSessionModel.SetMark, current: Bool) -> some View {
        Text(verbatim: mark.label)
            .font(ForgeWatchPalette.Font.caption.weight(.semibold))
            .foregroundStyle(mark.done ? ForgeWatchPalette.canvas
                             : current ? ForgeWatchPalette.training : ForgeWatchPalette.secondaryText)
            .frame(width: Self.dot, height: Self.dot)
            .background(Circle().fill(mark.done ? ForgeWatchPalette.positive : ForgeWatchPalette.tile))
            .overlay(Circle().strokeBorder(current ? ForgeWatchPalette.training : .clear, lineWidth: 1.5))
    }
}

/// The heart that beats at the measured pulse: one bounce per beat. Still while no pulse is known, on the
/// dimmed always-on screen and with Reduce Motion.
struct WatchBeatingHeart: View {
    let bpm: Int?
    var color: Color = ForgeWatchPalette.heart
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let bpm, bpm > 0, !isLuminanceReduced, !reduceMotion {
            TimelineView(.periodic(from: .now, by: 60 / Double(min(220, max(30, bpm))))) { context in
                heart.symbolEffect(.bounce.down, options: .speed(1.6), value: context.date)
            }
        } else {
            heart
        }
    }

    private var heart: some View {
        Image(systemName: "heart.fill")
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}
