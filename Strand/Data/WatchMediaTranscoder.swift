#if os(iOS)
import Foundation
import ImageIO
import UniformTypeIdentifiers
import StrandWatchLink

/// The wearer's consent to copy exercise animations to the Apple Watch. Off by default: the copy costs
/// watch storage and transfer time, so nothing is sent until the wearer turns it on in Settings.
enum WatchMediaPrefs {
    static let enabledKey = "noop.watch.exerciseMediaEnabled"
    /// Posted by the settings switch, so the bridge sends (or withdraws) the animations at once.
    static let changedNotification = Notification.Name("noop.watch.exerciseMediaChanged")

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
}

/// Turns the phone's exercise animations (GIF / APNG from the installed media pack) into the watch's
/// frame files (`WatchMediaFrames`): a few evenly spaced frames, downscaled to about 200 px, as JPEG.
/// The wrist cycles the frames; it never decodes a GIF.
///
/// Pure file work with ImageIO, no UI and no actor: the bridge runs it on a background task. Results are
/// cached in `directory` under a name derived from the exercise and the source file, so an unchanged pack
/// is not transcoded again on every sync.
enum WatchMediaTranscoder {
    struct Source: Sendable {
        let exerciseId: String
        let url: URL
    }

    struct Output: Sendable {
        let item: WatchMediaManifest.Item
        let fileURL: URL
    }

    static let maxPixelSize = 200
    static let maxFrames = 12
    static let jpegQuality = 0.6
    /// Used when a frame carries no delay of its own (and for a still image).
    static let defaultFrameDuration = 0.1

    /// Where transcoded files live until (and after) they are sent: Caches, since every file can be
    /// rebuilt from the media pack.
    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WatchExerciseMedia", isDirectory: true)
    }

    private static var indexURL: URL { directory.appendingPathComponent("index.json") }

    /// The watch file name for one source. Only letters, digits, "-" and "_", so it is a plain file name
    /// on the watch; the hash of the source path changes when the pack version (and so the file) does.
    static func fileName(for source: Source) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safe = String(source.exerciseId.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        // The suffix names the backdrop rule, so frames cut before it are transcoded and sent again.
        let hash = WatchLinkHash.fnv1a64(Data((source.url.path + "|backdrop-black-2").utf8))
        return "\(safe.prefix(60))-\(String(format: "%08llx", hash & 0xffff_ffff)).frames"
    }

    /// Transcodes every source that is not cached yet, in the given order, and returns one output per
    /// source that could be read. Sources ImageIO cannot open (video, a missing file) are skipped.
    static func transcode(_ sources: [Source]) -> [Output] {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var index = loadIndex()
        var outputs: [Output] = []
        var seen = Set<String>()
        for source in sources where seen.insert(source.exerciseId).inserted {
            let name = fileName(for: source)
            let target = directory.appendingPathComponent(name)
            if let cached = index[name], fm.fileExists(atPath: target.path) {
                outputs.append(Output(item: cached, fileURL: target))
                continue
            }
            guard let frames = frames(from: source.url), !frames.frames.isEmpty,
                  let data = try? WatchMediaFrames.encode(frames.frames),
                  (try? data.write(to: target, options: .atomic)) != nil else { continue }
            let item = WatchMediaManifest.Item(exerciseId: source.exerciseId, fileName: name, bytes: data.count,
                                               frameCount: frames.frames.count,
                                               frameDuration: frames.frameDuration)
            index[name] = item
            outputs.append(Output(item: item, fileURL: target))
        }
        saveIndex(index)
        return outputs
    }

    /// Up to `maxFrames` evenly spaced frames of an animation (or the one frame of a still), each
    /// downscaled and encoded as JPEG, with the time each shown frame stands for.
    static func frames(from url: URL) -> (frames: [Data], frameDuration: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        var total = 0.0
        for i in 0..<count { total += delay(source, index: i) }
        let picked = min(count, maxFrames)
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        var frames: [Data] = []
        for j in 0..<picked {
            let index = Int(Double(j) * Double(count) / Double(picked))
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, min(index, count - 1),
                                                                  thumbnailOptions as CFDictionary),
                  let jpeg = jpegData(WatchMediaBackdrop.blackened(image) ?? image) else { continue }
            frames.append(jpeg)
        }
        guard !frames.isEmpty else { return nil }
        let duration = count > 1 ? max(total / Double(frames.count), 0.02) : defaultFrameDuration
        return (frames, duration)
    }

    /// A manifest revision over what the items are, so the same selection always gives the same revision.
    static func revision(of items: [WatchMediaManifest.Item]) -> String {
        let data = (try? WatchLinkCoder.encoder().encode(items)) ?? Data()
        return String(format: "%016llx", WatchLinkHash.fnv1a64(data))
    }

    // MARK: - Pieces

    private static func delay(_ source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return defaultFrameDuration
        }
        var value: Double?
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            value = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
        } else if let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            value = (png[kCGImagePropertyAPNGUnclampedDelayTime] as? Double) ?? (png[kCGImagePropertyAPNGDelayTime] as? Double)
        }
        // Browsers treat a near-zero delay as "default speed"; so does this, or the loop would race.
        guard let value, value >= 0.02 else { return defaultFrameDuration }
        return value
    }

    private static func jpegData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString,
                                                                 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: jpegQuality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func loadIndex() -> [String: WatchMediaManifest.Item] {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([String: WatchMediaManifest.Item].self, from: data) else { return [:] }
        return decoded
    }

    private static func saveIndex(_ index: [String: WatchMediaManifest.Item]) {
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }
}
#endif
