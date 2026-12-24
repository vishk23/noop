import Foundation

/// The schema version both apps speak. A minor addition (a new optional field) keeps it; a change an
/// older reader would misread bumps it, and the reader parks the envelope and asks for an app update.
public enum WatchLinkSchema {
    public static let current = 1

    /// True when `schema` came from a newer contract than this build understands.
    public static func isFromNewerApp(_ schema: Int) -> Bool { schema > current }
}

/// The dictionary keys every WatchConnectivity payload uses. One place, so both ends cannot disagree.
public enum WatchLinkKey {
    /// `updateApplicationContext`: the encoded `WatchStateBundle` envelope.
    public static let bundle = "noop.bundle"
    /// `transferUserInfo` watch -> phone: one encoded `WatchWrite` envelope.
    public static let write = "noop.write"
    /// `transferUserInfo` phone -> watch: one encoded `WatchAck` envelope.
    public static let ack = "noop.ack"
    /// `sendMessage`: a request for the newest bundle.
    public static let requestLatest = "noop.requestLatest"
    /// `transferFile` metadata: which kind of file this is (`WatchFileKind`).
    public static let fileKind = "noop.fileKind"
    /// `transferFile` metadata: the revision of the file being sent (a completed workout: its id).
    public static let fileRevision = "noop.fileRevision"
    /// `transferFile` metadata for a media item: the file name it is stored under on the watch.
    public static let fileName = "noop.fileName"
}

/// What a transferred file holds.
public enum WatchFileKind: String, Codable, Sendable, CaseIterable {
    case trainingPack
    case mediaManifest
    case mediaItem
    case completedWorkout
}

/// A versioned wrapper around everything that crosses the link.
public struct WatchEnvelope<Payload: Codable>: Codable {
    public var schema: Int
    public var kind: String
    public var id: UUID
    public var createdAt: Date
    public var payload: Payload

    public init(kind: String, id: UUID = UUID(), createdAt: Date = Date(), schema: Int = WatchLinkSchema.current,
                payload: Payload) {
        self.schema = schema
        self.kind = kind
        self.id = id
        self.createdAt = createdAt
        self.payload = payload
    }
}

extension WatchEnvelope: Equatable where Payload: Equatable {}

/// Why an incoming envelope was not opened.
public enum WatchLinkDecodeError: Error, Equatable {
    /// Sent by a newer app; the reader shows "update the app" instead of guessing.
    case newerSchema(Int)
    /// The envelope's kind is not the one the caller asked for.
    case wrongKind(expected: String, found: String)
    /// Not a readable envelope at all.
    case unreadable
}

/// Encoding and decoding with one fixed strategy (ISO-8601 dates, sorted keys) on both ends.
public enum WatchLinkCoder {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    public static func encode<P: Codable>(_ envelope: WatchEnvelope<P>) throws -> Data {
        try encoder().encode(envelope)
    }

    private struct Header: Decodable {
        var schema: Int
        var kind: String
    }

    /// Opens an envelope, refusing one from a newer schema before reading its payload.
    public static func decode<P: Codable>(_ type: P.Type, kind: String, from data: Data) throws -> WatchEnvelope<P> {
        guard let header = try? decoder().decode(Header.self, from: data) else { throw WatchLinkDecodeError.unreadable }
        if WatchLinkSchema.isFromNewerApp(header.schema) { throw WatchLinkDecodeError.newerSchema(header.schema) }
        guard header.kind == kind else { throw WatchLinkDecodeError.wrongKind(expected: kind, found: header.kind) }
        do {
            return try decoder().decode(WatchEnvelope<P>.self, from: data)
        } catch {
            throw WatchLinkDecodeError.unreadable
        }
    }
}
