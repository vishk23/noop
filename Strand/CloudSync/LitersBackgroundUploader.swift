// Compiled ONLY on iOS builds with both CLOUD_SYNC (the untracked OuraSecrets.xcconfig) and LITERS
// (the generated Config/LitersLocal.xcconfig). A default build contains none of this code.
#if CLOUD_SYNC && LITERS && os(iOS)
import Foundation

/// Uploads liters files that are too big for a background sync window through a background
/// `URLSession`, which iOS keeps running after the app is suspended or killed.
///
/// ## Why
///
/// `LitersReplicator.push()` uploads synchronously, so the transfer dies with the process. A delta
/// (a few hundred KB) fits in a push-woken window; the full snapshot that follows a schema rewrite
/// or a VACUUM (about 1 GB for VK's store after the Forge upgrade) never did. iOS's only mechanism
/// for a transfer that outlives the app is a background session, which uploads from a file and
/// reports back through delegate callbacks, possibly to a relaunched process.
///
/// ## How
///
/// `CloudSyncUploader` calls `LitersReplicator.prepare`, which captures the WAL and describes the
/// next file the bucket is missing. Files at or under `foregroundLimitBytes` still go through
/// `push()` in the same sync. A bigger one is handed here: the body is liters' own durable,
/// immutable L0 file, uploaded in place (no copy, no extra disk). When the PUT finishes, possibly in
/// a process iOS relaunched for it, the response goes to `LitersReplicator.complete`, which checks
/// that the server acknowledged exactly that file before it advances the persisted position. If
/// more files are waiting it prepares and enqueues the next one. One upload at a time, in order:
/// the server accepts only the file that extends its log.
///
/// A failed or unacknowledged transfer is abandoned, never retried blindly: the next sync's prepare
/// re-derives the position from the bucket, and liters recognises a PUT that landed but whose
/// response was lost.
final class LitersBackgroundUploader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LitersBackgroundUploader()

    /// Stable across launches: iOS reconnects completions to the session with this identifier.
    static let identifier = "app.noop.cloudsync.liters-upload"

    /// Files up to this size go through the synchronous `push()`; bigger ones come here. A delta is
    /// normally well under 1 MB and a snapshot hundreds of MB, so the exact value barely matters.
    static let foregroundLimitBytes: UInt64 = 16 * 1024 * 1024

    /// How long a handed-off upload may stay unfinished before the next sync cancels it and takes
    /// the normal path again. Without this, a transfer iOS never schedules would withhold every
    /// later sync, including the `/ingest` escalation, for good.
    static let staleAfter: TimeInterval = 24 * 60 * 60

    /// `UserDefaults` breadcrumb of the in-flight upload: "<level>:<min>:<max>:<size> <date>".
    /// Read by the uploader's staleness check and, like every breadcrumb on this lane, by a person
    /// reading the container's preferences when something looks wrong.
    static let inFlightKey = "cloudsync.liters.backgroundUpload"
    static let inFlightStartedKey = "cloudsync.liters.backgroundUploadStarted"

    /// Set by `CloudSyncAppDelegate` when iOS relaunches the app to deliver this session's events;
    /// called once they have all been handled.
    nonisolated(unsafe) static var backgroundCompletionHandler: (@Sendable () -> Void)?

    private let lock = NSLock()
    /// Response bodies, collected per task. liters validates the body (it names the file it stored).
    private var bodies: [Int: Data] = [:]

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        // A snapshot can take a long time on a weak connection; let iOS keep trying for a day.
        configuration.timeoutIntervalForResource = Self.staleAfter
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    private override init() { super.init() }

    /// Reconnects to the background session, so completions that arrived while the app was not
    /// running are delivered. Called at launch and when iOS relaunches the app for this session.
    func activate() { _ = session }

    /// Whether an upload is running or queued in the session.
    func hasTaskInFlight() async -> Bool {
        let tasks = await session.allTasks
        return tasks.contains { $0.state == .running || $0.state == .suspended }
    }

    /// Whether the in-flight upload has outlived `staleAfter` (or has no recorded start).
    static func inFlightIsStale(now: Date = Date()) -> Bool {
        guard let started = UserDefaults.standard.object(forKey: inFlightStartedKey) as? Date else {
            return true
        }
        return now.timeIntervalSince(started) > staleAfter
    }

    /// Cancels every task in the session and forgets the prepared cursor.
    func cancelAll() async {
        for task in await session.allTasks { task.cancel() }
        LitersReplicator.shared.abandon()
        Self.clearInFlight()
    }

    /// Starts uploading `upload`. Returns false when another upload is already in the session.
    func enqueue(_ upload: PreparedUpload, snapshotted: Bool) async -> Bool {
        guard !(await hasTaskInFlight()) else { return false }
        return start(upload, snapshotted: snapshotted)
    }

    /// Creates and resumes the upload task. The caller has established that none is in flight.
    private func start(_ upload: PreparedUpload, snapshotted: Bool) -> Bool {
        guard let url = URL(string: upload.url) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = upload.method
        for header in upload.headers {
            request.setValue(header.value, forHTTPHeaderField: header.name)
        }
        let task = session.uploadTask(with: request, fromFile: URL(fileURLWithPath: upload.filePath))
        // Survives a relaunch, which is when it matters: the completion needs these to name the file.
        task.taskDescription = TaskTag(level: upload.level, minTxid: upload.minTxid,
                                       maxTxid: upload.maxTxid, size: upload.size,
                                       snapshotted: snapshotted).encoded
        task.countOfBytesClientExpectsToSend = Int64(upload.size)
        task.countOfBytesClientExpectsToReceive = 4 * 1024
        // The staleness clock is per file: each one gets `staleAfter` from its own start.
        UserDefaults.standard.set("\(task.taskDescription ?? "-") \(Date())", forKey: Self.inFlightKey)
        UserDefaults.standard.set(Date(), forKey: Self.inFlightStartedKey)
        task.resume()
        NSLog("liters: handed %llu bytes (txid %llu-%llu) to the background session",
              upload.size, upload.minTxid, upload.maxTxid)
        return true
    }

    private static func clearInFlight() {
        UserDefaults.standard.removeObject(forKey: inFlightKey)
        UserDefaults.standard.removeObject(forKey: inFlightStartedKey)
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); defer { lock.unlock() }
        bodies[dataTask.taskIdentifier, default: Data()].append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let body = bodies.removeValue(forKey: task.taskIdentifier) ?? Data()
        lock.unlock()

        guard let tag = TaskTag(task.taskDescription) else { return }
        if let error {
            // A cancel from `cancelAll` is ours and already handled.
            if (error as? URLError)?.code == .cancelled { return }
            finishFailed("transfer failed: \(error.localizedDescription)")
            return
        }
        guard let http = task.response as? HTTPURLResponse else {
            finishFailed("no HTTP response")
            return
        }
        guard let destination = LitersReplicator.currentDestination() else {
            finishFailed("cloud sync settings or the database path are unavailable")
            return
        }
        let headers: [HttpHeader] = http.allHeaderFields.compactMap { key, value in
            guard let name = key as? String else { return nil }
            return HttpHeader(name: name, value: "\(value)")
        }
        // Synchronous, on the session's own serial delegate queue (not the main thread), and on
        // purpose: iOS delivers `urlSessionDidFinishEvents` only after this returns, and the app may
        // be suspended as soon as that calls its completion handler. Work left running in a detached
        // task could be cut off before the position is persisted and the next file started.
        do {
            let done = try LitersReplicator.shared.complete(
                databasePath: destination.databasePath, endpoint: destination.endpoint,
                token: destination.token, level: tag.level, minTxid: tag.minTxid,
                maxTxid: tag.maxTxid, status: UInt16(clamping: http.statusCode),
                headers: headers, body: body)
            SyncReplicationTrial.shared?.record(snapshotted: tag.snapshotted,
                                             snapshotReason: "background-upload",
                                             bytesUploaded: Int64(tag.size),
                                             walBytes: 0,
                                             txid: tag.maxTxid)
            CloudSyncUploader.noteLiters(
                "background-pushed: bytes=\(tag.size) txid=\(tag.maxTxid) "
                + "already=\(done.alreadyComplete) more=\(done.morePending)")
            Self.clearInFlight()
            if done.morePending {
                startNext(destination)
            } else {
                CloudSyncUploader.resetLitersRetryStreak()
            }
        } catch {
            finishFailed("completion refused: \(error)")
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = Self.backgroundCompletionHandler
        Self.backgroundCompletionHandler = nil
        handler?()
    }

    // MARK: - Helpers

    /// After a file completes with more waiting: prepare the next one and keep going, in the
    /// background session if it is big, otherwise with one synchronous push. Runs inside the
    /// previous file's completion, so no task is in flight.
    private func startNext(_ destination: LitersReplicator.Destination) {
        do {
            let prepared = try LitersReplicator.shared.prepare(
                databasePath: destination.databasePath, endpoint: destination.endpoint,
                token: destination.token)
            guard let upload = prepared.upload else { return }
            if upload.size > Self.foregroundLimitBytes {
                _ = start(upload, snapshotted: prepared.snapshotted)
            } else {
                _ = try LitersReplicator.shared.push(
                    databasePath: destination.databasePath, endpoint: destination.endpoint,
                    token: destination.token)
            }
        } catch {
            // Not fatal: the next sync prepares again from the bucket's position.
            CloudSyncUploader.noteLiters("background-next failed: \(error)")
        }
    }

    private func finishFailed(_ why: String) {
        NSLog("liters: background upload failed — %@", why)
        LitersReplicator.shared.abandon()
        Self.clearInFlight()
        CloudSyncUploader.noteLiters("background-failed: \(why)")
        // Counts toward the `/ingest` escalation, so a background path that keeps failing still
        // degrades to the proven whole-database upload.
        _ = CloudSyncUploader.bumpLitersRetryStreak()
    }

    /// What a task needs to remember across a relaunch, kept in `taskDescription`.
    struct TaskTag: Equatable {
        let level: UInt8
        let minTxid: UInt64
        let maxTxid: UInt64
        let size: UInt64
        let snapshotted: Bool

        init(level: UInt8, minTxid: UInt64, maxTxid: UInt64, size: UInt64, snapshotted: Bool) {
            self.level = level
            self.minTxid = minTxid
            self.maxTxid = maxTxid
            self.size = size
            self.snapshotted = snapshotted
        }

        init?(_ encoded: String?) {
            guard let parts = encoded?.split(separator: ":"), parts.count == 5,
                  let level = UInt8(parts[0]), let minTxid = UInt64(parts[1]),
                  let maxTxid = UInt64(parts[2]), let size = UInt64(parts[3]) else { return nil }
            self.init(level: level, minTxid: minTxid, maxTxid: maxTxid, size: size,
                      snapshotted: parts[4] == "1")
        }

        var encoded: String { "\(level):\(minTxid):\(maxTxid):\(size):\(snapshotted ? 1 : 0)" }
    }
}
#endif // CLOUD_SYNC && LITERS && os(iOS)
