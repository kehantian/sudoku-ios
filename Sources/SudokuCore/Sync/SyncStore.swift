import Foundation

/// One synced document as the server holds it (sync plan B6, Y2 redesign §3.2). `key` is the record name (see
/// `SyncDocuments`), `payload` the JSON bytes, `schema` the document schema of the build that wrote it, and `tag` the
/// server's opaque change tag (nil = insert-only: the write succeeds only if the server has no copy).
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
    /// The server's copy changed since `tag` ("server record changed"), or a copy exists for an insert-only write;
    /// `server` is that copy, with its tag.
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
    /// The signed-in iCloud account is no longer the one this store instance serves.
    case accountChanged
    /// Anything else.
    case failed
}

/// The seam between the sync core (pure Foundation) and a server (Y2 redesign §3.5). A future CloudKit adapter
/// implements it; `InMemorySyncStore` is the test fake. An implementation holds no merge logic and no state about
/// what the device knows: every pass reads the whole zone.
///
/// Contract:
/// - One store instance serves one account. Once the account changes, every throwing call (`fetchAll`, `save`)
///   throws `.accountChanged` for the rest of the instance's life; `availability()` never throws.
/// - `fetchAll` returns every document of the zone with its tag; paging is the store's job. With
///   `createZone: true` a missing zone is created (empty); with `false` a missing zone throws `.zoneMissing`.
/// - `save` writes only if the server's copy still has `document.tag` (nil: only if there is no copy); otherwise it
///   returns `.conflict` with the server's copy. It throws `.zoneMissing` when the zone is gone.
public protocol SyncStore: Sendable {
    func availability() async -> SyncAvailability
    func fetchAll(createZone: Bool) async throws -> [SyncDocument]
    func save(_ document: SyncDocument) async throws -> SyncSaveResult
}
