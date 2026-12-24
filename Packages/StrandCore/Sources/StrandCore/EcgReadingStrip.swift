import Foundation
import WhoopStore

/// A saved reading's packets as one 100 Hz strip, and the form of it the screens draw.
public enum EcgReadingStrip {
    public static let sampleRate = 100
    /// `strapSubseconds` counts 1/32768 s.
    private static let ticksPerSecond = 32_768
    /// A jump longer than this is not a gap in one reading but an unusable clock.
    private static let maximumGapSeconds = 120

    /// Lost data becomes a gap (nil) as long as the strap's own clock says. A packet without a usable clock,
    /// or one whose clock steps backwards, keeps the nominal place right after the packet before it.
    /// Adopted from CreasyBear/goose (`CoreEcg.flatten`) by @CreasyBear.
    public static func flatten(_ packets: [EcgReadingPacketRow]) -> [Int16?] {
        var out: [Int16?] = []
        var origin: Int?
        var gap = 0   // placeholders not yet resolved by a following packet's clock
        for packet in packets {
            if packet.isPlaceholder { gap += 1; continue }
            var start = out.count + gap * sampleRate
            if let sec = packet.strapSeconds, let sub = packet.strapSubseconds, sec > 0, (0..<ticksPerSecond).contains(sub) {
                let ticks = sec * ticksPerSecond + sub
                if let origin {
                    let clocked = ((ticks - origin) * sampleRate + ticksPerSecond / 2) / ticksPerSecond
                    // Ordinary packets follow each other without a hole: only a real loss moves one.
                    let lost = clocked - out.count
                    if gap > 0, lost > 0, lost <= maximumGapSeconds * sampleRate { start = clocked }
                } else {
                    origin = ticks - out.count * ticksPerSecond / sampleRate
                }
            }
            if start > out.count { out.append(contentsOf: repeatElement(nil, count: start - out.count)) }
            out.append(contentsOf: packet.samples.map(Optional.some))
            gap = 0
        }
        if gap > 0 { out.append(contentsOf: repeatElement(nil, count: gap * sampleRate)) }
        return out
    }

    /// Display only: a centred 0.6 s moving mean removed, then the light [1, 4, 6, 4, 1] / 16 kernel, so the
    /// trace sits on its line the way a monitor shows it. Gaps restart the window and stay gaps.
    public static func centered(_ samples: [Int16?], window: Int = 61) -> [Double?] {
        var out = [Double?](repeating: nil, count: samples.count)
        var start = 0
        while start < samples.count {
            guard samples[start] != nil else { start += 1; continue }
            var end = start
            while end < samples.count, samples[end] != nil { end += 1 }
            var prefix = [0.0]
            prefix.reserveCapacity(end - start + 1)
            for i in start..<end { prefix.append(prefix[prefix.count - 1] + Double(samples[i] ?? 0)) }
            let half = window / 2
            let count = end - start
            for i in 0..<count {
                let lo = max(0, i - half)
                let hi = min(count, i + half + 1)
                out[start + i] = Double(samples[start + i] ?? 0) - (prefix[hi] - prefix[lo]) / Double(hi - lo)
            }
            start = end
        }
        return smoothed(out)
    }

    public static func smoothed(_ samples: [Double?]) -> [Double?] {
        let kernel: [Double] = [1, 4, 6, 4, 1]
        var out = samples
        for i in samples.indices {
            guard samples[i] != nil else { continue }
            var sum = 0.0
            var weight = 0.0
            for (k, w) in kernel.enumerated() {
                let j = i + k - 2
                guard samples.indices.contains(j), let value = samples[j] else { continue }
                sum += value * w
                weight += w
            }
            out[i] = sum / weight
        }
        return out
    }

    /// Three seconds from the middle, thinned for a small line in a list row; empty when there is too little.
    public static func excerpt(_ samples: [Int16?]) -> [Double] {
        let window = sampleRate * 3
        guard samples.count > window else { return [] }
        let start = (samples.count - window) / 2
        return stride(from: start, to: start + window, by: max(window / 180, 1)).compactMap { samples[$0].map(Double.init) }
    }
}
