import Foundation

/// Display smoothing for a night's stage runs: brief fragments are absorbed into their longer neighbour until every
/// run lasts at least `minDuration`. Render-only, like `Hypnogram.displaySmoothed` in StrandDesign (the same
/// algorithm): totals and shares are computed from the raw runs elsewhere. Lives here so the stage lanes on iOS
/// and Android draw from one implementation.
public enum StageRunSmoothing {
    public struct Run: Equatable, Sendable {
        public let stage: String
        public let start: Double
        public let end: Double
        public init(stage: String, start: Double, end: Double) {
            self.stage = stage
            self.start = start
            self.end = end
        }
        public var duration: Double { max(0, end - start) }
    }

    /// - Parameter sorted: runs ascending by start.
    public static func smooth(_ sorted: [Run], minDuration: Double) -> [Run] {
        guard sorted.count > 2 else { return sorted }

        // Coalesce adjacent same-stage runs (also bridges the zero-length seams between epochs).
        func coalesce(_ runs: [Run]) -> [Run] {
            var out: [Run] = []
            for r in runs {
                if let last = out.last, last.stage == r.stage, r.start - last.end < 1 {
                    out[out.count - 1] = Run(stage: last.stage, start: last.start, end: r.end)
                } else {
                    out.append(r)
                }
            }
            return out
        }

        var runs = coalesce(sorted)
        // Absorb the shortest sub-threshold fragment into its longer neighbour, re-coalescing after each pass.
        while runs.count > 1 {
            guard let idx = runs.indices
                .filter({ runs[$0].duration < minDuration })
                .min(by: { runs[$0].duration < runs[$1].duration }) else { break }
            let victim = runs[idx]
            let prev = idx > 0 ? runs[idx - 1] : nil
            let next = idx < runs.count - 1 ? runs[idx + 1] : nil
            if let p = prev, let n = next {
                if p.duration >= n.duration {
                    runs[idx - 1] = Run(stage: p.stage, start: p.start, end: victim.end)
                } else {
                    runs[idx + 1] = Run(stage: n.stage, start: victim.start, end: n.end)
                }
            } else if let p = prev {
                runs[idx - 1] = Run(stage: p.stage, start: p.start, end: victim.end)
            } else if let n = next {
                runs[idx + 1] = Run(stage: n.stage, start: victim.start, end: n.end)
            } else {
                break
            }
            runs.remove(at: idx)
            runs = coalesce(runs)
        }
        return runs
    }
}
