import Foundation

/// The exercise illustrations are drawn on white; on the watch's black screen that white reads as a
/// glaring card. Before the frames are sent, the white that surrounds the figure becomes black: only the
/// near-white region that reaches the image border, so white inside the figure (a shirt, a bench) stays.
/// The light fringe where the figure meets the old background is darkened in step, so no halo is left.
///
/// Works on a plain RGBA buffer (8 bits a channel, rows without padding), so the rule is tested without
/// any image framework and the phone only draws and encodes around it.
public enum WatchMediaBackdrop {
    /// The lowest channel a pixel needs to count as background white.
    public static let whiteFloor: UInt8 = 225
    /// Below this the fringe is left as it is.
    public static let fringeFloor: UInt8 = 170
    /// Enclosed pockets must be this white throughout (drawn white parts are shaded below it).
    public static let pocketFloor: UInt8 = 242
    /// The smallest pocket, as a share of the image, that is taken for background.
    public static let minPocketShare = 0.002
    /// Background is grey-white, not a pale colour: the channels stay this close together.
    public static let maxSpread: UInt8 = 30

    public static func blackenBackground(rgba: inout [UInt8], width: Int, height: Int) {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return }
        func channels(_ i: Int) -> (lo: UInt8, hi: UInt8) {
            let r = rgba[i * 4], g = rgba[i * 4 + 1], b = rgba[i * 4 + 2]
            return (min(r, g, b), max(r, g, b))
        }
        func isWhite(_ i: Int) -> Bool {
            let c = channels(i)
            return c.lo >= whiteFloor && c.hi - c.lo <= maxSpread
        }

        // Flood from every white border pixel.
        var background = [Bool](repeating: false, count: width * height)
        var stack: [Int] = []
        func seed(_ x: Int, _ y: Int) {
            let i = y * width + x
            if !background[i], isWhite(i) { background[i] = true; stack.append(i) }
        }
        for x in 0..<width { seed(x, 0); seed(x, height - 1) }
        for y in 0..<height { seed(0, y); seed(width - 1, y) }
        while let i = stack.popLast() {
            let x = i % width, y = i / width
            if x > 0 { seed(x - 1, y) }
            if x < width - 1 { seed(x + 1, y) }
            if y > 0 { seed(x, y - 1) }
            if y < height - 1 { seed(x, y + 1) }
        }

        // Enclosed pockets of paper white.
        let minPocket = max(4, Int(Double(width * height) * minPocketShare))
        var visited = background
        for start in 0..<(width * height) where !visited[start] {
            let c = channels(start)
            guard c.lo >= pocketFloor, c.hi - c.lo <= maxSpread else { continue }
            var region = [start]
            var queue = [start]
            visited[start] = true
            var plain = true
            while let i = queue.popLast() {
                let x = i % width, y = i / width
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < width && ny < height {
                    let n = ny * width + nx
                    guard !visited[n], isWhite(n) else { continue }
                    visited[n] = true
                    if channels(n).lo < pocketFloor { plain = false }
                    region.append(n)
                    queue.append(n)
                }
            }
            if plain, region.count >= minPocket { for i in region { background[i] = true } }
        }

        // Darken the light fringe next to the background, then the background itself.
        var fringe: [(Int, Double)] = []
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                guard !background[i] else { continue }
                var touches = false
                for dy in -1...1 where !touches {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        if nx >= 0, ny >= 0, nx < width, ny < height, background[ny * width + nx] { touches = true; break }
                    }
                }
                guard touches else { continue }
                let c = channels(i)
                guard c.lo >= fringeFloor, c.hi - c.lo <= maxSpread * 2 else { continue }
                let t = min(1, Double(c.lo - fringeFloor) / Double(whiteFloor - fringeFloor))
                fringe.append((i, 1 - t))
            }
        }
        for (i, keep) in fringe {
            for k in 0..<3 { rgba[i * 4 + k] = UInt8((Double(rgba[i * 4 + k]) * keep).rounded()) }
        }
        for i in 0..<(width * height) where background[i] {
            rgba[i * 4] = 0
            rgba[i * 4 + 1] = 0
            rgba[i * 4 + 2] = 0
        }
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

extension WatchMediaBackdrop {
    /// The image with its surrounding white turned black. A transparent backdrop counts as white. Nil when
    /// the pixels cannot be read.
    public static func blackened(_ image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.noneSkipLast.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return false }
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        blackenBackground(rgba: &pixels, width: width, height: height)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
#endif
