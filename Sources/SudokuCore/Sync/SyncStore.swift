import Foundation

/// One synced document as the server holds it (sync plan B6). `key` is the record name (see `SyncDocuments`),
/// `payload` the JSON bytes, `schema` the document schema of the build that wrote it, and `tag` the server's opaque
/// change tag (nil for a document this device has never seen on the server).
public struct SyncDocument: Hashable, Sendable {
    public let key: String
    public var payload: Data
    public var schema: Int
    /// Opaque server change tag.
    public var tag: Data?

    public init(key: String, payload: Data, schema: Int, tag: Data? = nil) {
        self.key = key
        self.payload = payload
        self.schema = schema
        self.tag = tag
    }
}

public enum SyncSaveResult: Sendable {
    /// Written; `tag` is the document's new change tag.
    case saved(tag: Data)
    /// The server's copy changed since `tag` ("server record changed"); `server` is that copy, with its tag.
    case conflict(server: SyncDocument)
}

public enum SyncAvailability: Sendable {
    /// `userHash`: a hash of the account's user record name (never uploaded; only compared, to notice a switch).
    case available(userHash: String)
    /// Signed out, restricted, or iCloud switched off for this app.
    case unavailable
}

/// What a `SyncStore` may throw. Any other error is treated like `.offline(retryAfter: nil)`.
public enum SyncStoreError: Error, Hashable, Sendable {
    /// Network or service failure; `retryAfter` in seconds when the server names one.
    case offline(retryAfter: Int?)
    /// The account's storage is full (uploads only).
    case quotaExceeded
    /// The zone does not exist (see the contract on `SyncStore`).
    case zoneMissing
    /// The change token is no longer valid; the engine fetches everything again.
    case tokenExpired
    /// Anything else.
    case failed
}

/// The seam between the sync engine (Core, pure Foundation) and a server. A future CloudKit adapter implements
/// it; `InMemorySyncStore` is the test fake. An implementation holds no merge logic.
///
/// Contract the engine relies on:
/// - `changes(since: nil)` returns every document of the zone and **creates the zone when it does not exist**
///   (first sync of a device, or the user turning sync on again). It handles paging itself and returns one
///   complete answer.
/// - `changes(since: token)` with a token throws `.zoneMissing` when the zone is gone (the user deleted the app's
///   iCloud data) and `.tokenExpired` when the token can no longer be used.
/// - `save` writes only if the server's copy still has `document.tag` (nil: only if there is no copy);
///   otherwise it returns `.conflict` with the server's copy. It throws `.zoneMissing` when the zone is gone and
///   never creates the zone.
/// - `delete` is part of the seam for maintenance; the engine never calls it (an emptied save slot is a tombstone
///   document, not a deletion).
public protocol SyncStore: Sendable {
    func availability() async -> SyncAvailability
    func changes(since token: Data?) async throws -> (changed: [SyncDocument], deleted: [String], token: Data?)
    func save(_ document: SyncDocument) async throws -> SyncSaveResult
    func delete(key: String, tag: Data?) async throws
}
