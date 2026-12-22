import Foundation

/// A `SyncStore` in memory: the test fake (sync plan B6, Y2 redesign §3.5). Every instance made with
/// `init(sharingServerWith:)` talks to the same in-memory server, so several instances are several devices on one
/// account, or the store the app recreates after `SyncState.resetForEnable()`. The scripting calls (`setAccount`,
/// `setOffline`, `deleteZone`, …) act on that shared server; `callCount` and `savedKeys` belong to the instance.
///
/// Like the real store, an instance serves one account: it binds to the first account it sees available, and once
/// the server's account differs, `fetchAll` and `save` throw `.accountChanged` for good (a new instance is needed).
/// The zone does not exist until a fetch may create it (or a test calls `put`).
public final class InMemorySyncStore: SyncStore, @unchecked Sendable {

    public enum Call: Hashable, Sendable {
        case availability, fetchAll, save
    }

    private let server: InMemorySyncServer
    // The instance's own state; guarded by the server's lock, like everything else.
    private var boundUser: String? = nil
    private var accountSwitched: Bool = false
    private var calls: [Call: Int] = [:]
    private var savedKeyLog: [String] = []

    /// A new, empty server (no zone, account "user-1").
    public init() {
        self.server = InMemorySyncServer()
    }

    /// A new store instance on `other`'s server: another device on the account, or a recreated store.
    public init(sharingServerWith other: InMemorySyncStore) {
        self.server = other.server
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        server.lock.lock()
        defer { server.lock.unlock() }
        return try body()
    }

    // MARK: - Scripting (shared server)

    /// What `availability()` answers from now on, on every instance.
    public func setAccount(_ availability: SyncAvailability) {
        locked { server.account = availability }
    }

    /// While on, `fetchAll` and `save` throw `.offline(retryAfter:)`.
    public func setOffline(_ on: Bool, retryAfter: Int? = nil) {
        locked {
            server.offline = on
            server.offlineRetryAfter = on ? retryAfter : nil
        }
    }

    /// While on, `save` throws `.quotaExceeded`; `fetchAll` still works.
    public func setQuotaFull(_ on: Bool) {
        locked { server.quotaFull = on }
    }

    /// The next `fetchAll` or `save` (whichever `operation` names) on any instance throws `error` (queued, first in
    /// first out). `availability()` never throws, so `.availability` entries are never used.
    public func failNext(_ operation: Call, with error: SyncStoreError) {
        locked { server.failures[operation, default: []].append(error) }
    }

    /// The user deleted the app's iCloud data: all documents and the zone are gone.
    public func deleteZone() {
        locked {
            server.entries = [:]
            server.zoneExists = false
        }
    }

    /// Another device writes `document` (its tag is ignored) immediately before the next `save` of the same key,
    /// one queued write per save call. That save then meets a changed server copy.
    public func writeBeforeNextSave(_ document: SyncDocument) {
        locked { server.interleaved[document.key, default: []].append(document) }
    }

    /// Writes a document as another device would, whatever is there; creates the zone. Returns the new tag.
    @discardableResult
    public func put(key: String, payload: Data, schema: Int) -> Data {
        return locked {
            server.zoneExists = true
            return server.write(key: key, payload: payload, schema: schema)
        }
    }

    // MARK: - Inspection

    /// The server's copy of `key`, with its tag.
    public func document(_ key: String) -> SyncDocument? {
        return locked { server.current(key) }
    }

    /// The server's document keys, sorted.
    public var keys: [String] {
        return locked { server.entries.keys.sorted() }
    }

    public var zoneExists: Bool {
        return locked { server.zoneExists }
    }

    /// Calls of `operation` on this instance (for "never called" checks; plan N6: no exact counts otherwise).
    public func callCount(_ operation: Call) -> Int {
        return locked { calls[operation] ?? 0 }
    }

    /// Keys of the `save` calls on this instance so far, in order (successful or not).
    public var savedKeys: [String] {
        return locked { savedKeyLog }
    }

    // MARK: - SyncStore

    public func availability() async -> SyncAvailability {
        return locked { availabilityLocked() }
    }

    public func fetchAll(createZone: Bool) async throws -> [SyncDocument] {
        return try locked { try fetchAllLocked(createZone: createZone) }
    }

    public func save(_ document: SyncDocument) async throws -> SyncSaveResult {
        return try locked { try saveLocked(document) }
    }

    // MARK: - Under the lock

    private func availabilityLocked() -> SyncAvailability {
        calls[.availability, default: 0] += 1
        let account: SyncAvailability = server.account
        if case .available(let userHash) = account {
            if let bound = boundUser {
                if bound != userHash { accountSwitched = true }
            } else {
                boundUser = userHash
            }
        }
        return account
    }

    /// Counts the call, then throws a queued failure, an account switch, or the offline state.
    private func begin(_ operation: Call) throws {
        calls[operation, default: 0] += 1
        if var queue = server.failures[operation], !queue.isEmpty {
            let error: SyncStoreError = queue.removeFirst()
            server.failures[operation] = queue
            throw error
        }
        if accountSwitched { throw SyncStoreError.accountChanged }
        switch server.account {
        case .unavailable:
            throw SyncStoreError.offline(retryAfter: nil)
        case .available(let userHash):
            if let bound = boundUser {
                if bound != userHash {
                    accountSwitched = true
                    throw SyncStoreError.accountChanged
                }
            } else {
                boundUser = userHash
            }
        }
        if server.offline { throw SyncStoreError.offline(retryAfter: server.offlineRetryAfter) }
    }

    private func fetchAllLocked(createZone: Bool) throws -> [SyncDocument] {
        try begin(.fetchAll)
        if !server.zoneExists {
            guard createZone else { throw SyncStoreError.zoneMissing }
            server.zoneExists = true
        }
        var all: [SyncDocument] = []
        for key in server.entries.keys.sorted() {
            if let document = server.current(key) { all.append(document) }
        }
        return all
    }

    private func saveLocked(_ document: SyncDocument) throws -> SyncSaveResult {
        savedKeyLog.append(document.key)
        try begin(.save)
        if !server.zoneExists { throw SyncStoreError.zoneMissing }
        if server.quotaFull { throw SyncStoreError.quotaExceeded }
        if var queue = server.interleaved[document.key], !queue.isEmpty {
            let other: SyncDocument = queue.removeFirst()
            server.interleaved[document.key] = queue
            _ = server.write(key: other.key, payload: other.payload, schema: other.schema)
        }
        if let existing = server.current(document.key) {
            if existing.tag != document.tag { return SyncSaveResult.conflict(server: existing) }
        } else if document.tag != nil {
            // A tag for a copy that no longer exists: not something this fake's zone can produce short of
            // `deleteZone` (which throws `.zoneMissing` above); fail the call rather than guess.
            throw SyncStoreError.failed
        }
        let newTag: Data = server.write(key: document.key, payload: document.payload, schema: document.schema)
        return SyncSaveResult.saved(tag: newTag)
    }
}

/// The server behind one or more `InMemorySyncStore` instances. Every access holds `lock`.
private final class InMemorySyncServer: @unchecked Sendable {

    struct Entry {
        var payload: Data
        var schema: Int
        var version: Int
    }

    let lock = NSLock()
    var entries: [String: Entry] = [:]
    /// Never reset (not even by `deleteZone`), so a tag is never handed out twice.
    var counter: Int = 0
    var zoneExists: Bool = false
    var account: SyncAvailability = SyncAvailability.available(userHash: "user-1")
    var offline: Bool = false
    var offlineRetryAfter: Int? = nil
    var quotaFull: Bool = false
    var failures: [InMemorySyncStore.Call: [SyncStoreError]] = [:]
    var interleaved: [String: [SyncDocument]] = [:]

    func tag(_ version: Int) -> Data {
        return Data(String(version).utf8)
    }

    func current(_ key: String) -> SyncDocument? {
        guard let entry = entries[key] else { return nil }
        return SyncDocument(key: key, payload: entry.payload, schema: entry.schema, tag: tag(entry.version))
    }

    func write(key: String, payload: Data, schema: Int) -> Data {
        counter += 1
        entries[key] = Entry(payload: payload, schema: schema, version: counter)
        return tag(counter)
    }
}
