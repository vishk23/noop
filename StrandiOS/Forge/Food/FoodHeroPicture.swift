#if os(iOS)
import SwiftUI

/// The Food page's picture: a still life of fresh food behind the title, fading into the scene before the
/// plate, as the night photo does on the Sleep page. Decorative only. The asset carries a daylight version for the
/// light appearance, so the picture never sits as a dark block on the light canvas.
struct FoodHeroPicture: View {
    var height: CGFloat = 400

    var body: some View {
        Image("foodHero")
            .resizable()
            .scaledToFill()
            // The food sits on the right of the photo; a narrow screen keeps that side.
            .frame(maxWidth: .infinity, maxHeight: height, alignment: .trailing)
            .frame(height: height)
            .clipped()
            // Calmer than the photo itself, as Today's scene (calm-chrome round, 2026-12-14): the plate below
            // carries the page's colour.
            .saturation(0.7)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.3),
                                       .init(color: .black.opacity(0.3), location: 0.58), .init(color: .clear, location: 0.8)],
                               startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
