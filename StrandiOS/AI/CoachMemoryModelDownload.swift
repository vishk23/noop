import Foundation
import CryptoKit

/// The coach memory's embedding model on the iPhone (owner, 2026-12-12): no longer inside the app but downloaded once,
/// in the setup or from the coach's settings, from the fork's own release and checked against the pinned SHA-256
/// (`Tools/bootstrap-nomic.sh`) before the memory may use it. Kept in Application Support, which an app update leaves
/// in place, and kept out of the phone's backup (it can always be downloaded again). Nothing about the wearer is sent.
/// Twin of the Android `CoachMemoryModel`.
@MainActor
final class CoachMemoryModelDownload: ObservableObject {
    static let shared = CoachMemoryModelDownload()

    static let fileName = "\(NomicTextEmbeddingProvider.bundledFilename).\(NomicTextEmbeddingProvider.bundledExtension)"
    static let sha256 = "b5fb2811647b8ef461519a68a3bf67014a84a66a130c8a2af9413ff9f06d3f22"
    static let sizeBytes: Int64 = 344_000_000
    static let remoteURL = URL(string: "https://github.com/DX23876/noop_forge/releases/download/coach-memory-model/\(fileName)")!

    /// Why the last download did not finish, for the page to say.
    enum Failure: String { case download, checksum, storage }

    /// 0...1 while a download runs, nil otherwise.
    @Published private(set) var progress: Double?
    @Published private(set) var failure: Failure?
    @Published private(set) var isDownloaded = CoachMemoryModelDownload.modelFileExists

    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?

    /// Where the model lives: Application Support/coach-memory, beside the memory's own index.
    nonisolated static var fileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("coach-memory", isDirectory: true).appendingPathComponent(fileName)
    }

    nonisolated static var modelFileExists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    /// The model to use: the downloaded file, or one a development build still carries in its bundle.
    nonisolated static var installedModelURL: URL? {
        if modelFileExists { return fileURL }
        return Bundle.main.url(forResource: NomicTextEmbeddingProvider.bundledFilename,
                               withExtension: NomicTextEmbeddingProvider.bundledExtension)
    }

    var isRunning: Bool { progress != nil }

    /// Starts the download, unless it runs or the model is here.
    func start() {
        guard task == nil, !Self.modelFileExists else { return }
        failure = nil
        progress = 0
        var request = URLRequest(url: Self.remoteURL)
        request.setValue("NOOP-Forge/1 (offline-first health app; coach memory model)", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.downloadTask(with: request) { [weak self] location, response, error in
            // The temporary file goes away when this returns, so it moves aside here first.
            var moved: URL?
            if let location, error == nil, (response as? HTTPURLResponse)?.statusCode == 200 {
                let aside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                if (try? FileManager.default.moveItem(at: location, to: aside)) != nil { moved = aside }
            }
            Task { @MainActor in await self?.finish(moved) }
        }
        observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in if self?.task != nil { self?.progress = min(1, max(0, fraction)) } }
        }
        self.task = task
        task.resume()
    }

    func cancel() {
        task?.cancel()
        reset()
    }

    /// Removes the model; the memory falls back to keywords and its index waits for a model again.
    func delete() async {
        await CoachSemanticMemory.shared.uninstallModel()
        try? FileManager.default.removeItem(at: Self.fileURL)
        isDownloaded = false
    }

    private func finish(_ file: URL?) async {
        // `cancel()` already cleared the task: the wearer stopped it, which is no failure to report.
        guard task != nil else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        defer { reset() }
        guard let file else { failure = .download; return }
        let matches = await Task.detached(priority: .utility) { Self.hash(of: file) == Self.sha256 }.value
        guard matches else {
            try? FileManager.default.removeItem(at: file)
            failure = .checksum
            return
        }
        var target = Self.fileURL
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: file, to: target)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
        } catch {
            try? FileManager.default.removeItem(at: file)
            failure = .storage
            return
        }
        isDownloaded = true
        await CoachSemanticMemory.shared.install(provider: NomicTextEmbeddingProvider(modelURL: target))
    }

    private func reset() {
        observation = nil
        task = nil
        progress = nil
    }

    /// SHA-256 of a file read in 1 MB pieces, as lowercase hex; nil when it cannot be read.
    nonisolated static func hash(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
