import Foundation

/// A `SyncStore` in memory: the test fake (sync plan B6). Two engines that share one instance are two devices on
/// one account. It can be scripted to be offline, fail once, report a full quota, lose its zone, expire its
/// tokens, change the account, and have "another device" write just before a save (a conflict).
///
/// The zone does not exist until a fetch permits creation (or a test calls `put`).
public final class InMemorySyncStore: SyncStore, @unchecked Sendable {

    public enum Call: Hashable, Sendable {
        case availability, changes, save, delete
    }

    private struct Entry {
        var payload: Data
        var schema: Int
        var version: Int
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    /// Key → change counter of its deletion.
    private var deletions: [String: Int] = [:]
    private var counter: Int = 0
    /// Bumped when tokens expire; a token of another epoch is expired.
    private var epoch: Int = 0
    private var zoneIdentity = UUID()
    private var zoneExists: Bool = false
    private var account: SyncAvailability = SyncAvailability.available(userHash: "user-1")
    private var offline: Bool = false
    private var offlineRetryAfter: Int? = nil
    private var quotaFull: Bool = false
    private var failures: [Call: [SyncStoreError]] = [:]
    private var interleaved: [String: [SyncDocument]] = [:]
    private var calls: [Call: Int] = [:]
    private var savedKeyLog: [String] = []

    public init() {}

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - Scripting

    /// What `availability()` answers from now on.
    public func setAccount(_ availability: SyncAvailability) {
        locked { account = availability }
    }

    /// While on, `changes` and `save` throw `.offline(retryAfter:)`.
    public func setOffline(_ on: Bool, retryAfter: Int? = nil) {
        locked {
            offline = on
            offlineRetryAfter = on ? retryAfter : nil
        }
    }

    /// While on, `save` throws `.quotaExceeded`; `changes` still works.
    public func setQuotaFull(_ on: Bool) {
        locked { quotaFull = on }
    }

    /// The next call of `operation` throws `error` (queued, first in first out).
    public func failNext(_ operation: Call, with error: SyncStoreError) {
        locked { failures[operation, default: []].append(error) }
    }

    /// Every token handed out so far is expired.
    public func expireTokens() {
        locked { epoch += 1 }
    }

    /// The user deleted the app's iCloud data: all documents and the zone are gone.
    public func deleteZone() {
        locked {
            entries = [:]
            deletions = [:]
            zoneExists = false
            zoneIdentity = UUID()
        }
    }

    /// Another device writes `document` (its tag is ignored) immediately before the next `save` of the same key,
    /// one queued write per save call. That save then meets a changed server copy.
    public func writeBeforeNextSave(_ document: SyncDocument) {
        locked { interleaved[document.key, default: []].append(document) }
    }

    /// Writes a document as another device would, whatever is there; creates the zone. Returns the new tag.
    @discardableResult
    public func put(key: String, payload: Data, schema: Int) -> Data {
        return locked {
            zoneExists = true
            return write(key: key, payload: payload, schema: schema)
        }
    }

    // MARK: - Inspection

    public func document(_ key: String) -> SyncDocument? {
        return locked { current(key) }
    }

    public var keys: [String] {
        return locked { entries.keys.sorted() }
    }

    public func callCount(_ operation: Call) -> Int {
        return locked { calls[operation] ?? 0 }
    }

    /// Keys of the `save` calls so far, in order (successful or not).
    public var savedKeys: [String] {
        return locked { savedKeyLog }
    }

    // MARK: - SyncStore

    public func availability() async -> SyncAvailability {
        return locked {
            calls[.availability, default: 0] += 1
            return account
        }
    }

    public func changes(since token: Data?, allowZoneCreation: Bool, expectedUserHash: String) async throws
        -> (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data) {
        return try locked {
            try changesLocked(since: token, allowZoneCreation: allowZoneCreation, expectedUserHash: expectedUserHash)
        }
    }

    public func save(_ document: SyncDocument, zoneIdentity: Data, expectedUserHash: String) async throws
        -> SyncSaveResult {
        return try locked {
            try saveLocked(document, zoneIdentity: zoneIdentity, expectedUserHash: expectedUserHash)
        }
    }

    public func delete(key: String, tag: Data?) async throws {
        try locked { try deleteLocked(key: key, tag: tag) }
    }

    // MARK: - Under the lock

    private func count(_ operation: Call) throws {
        calls[operation, default: 0] += 1
        if var queue = failures[operation], !queue.isEmpty {
            let error: SyncStoreError = queue.removeFirst()
            failures[operation] = queue
            throw error
        }
    }

    private func tag(_ version: Int) -> Data {
        return Data(String(version).utf8)
    }

    private func current(_ key: String) -> SyncDocument? {
        guard let entry = entries[key] else { return nil }
        return SyncDocument(key: key, payload: entry.payload, schema: entry.schema, tag: tag(entry.version))
    }

    private func write(key: String, payload: Data, schema: Int) -> Data {
        counter += 1
        entries[key] = Entry(payload: payload, schema: schema, version: counter)
        deletions[key] = nil
        return tag(counter)
    }

    private func tokenData() -> Data {
        return Data("\(zoneIdentity.uuidString):\(epoch):\(counter)".utf8)
    }

    private func position(of token: Data) throws -> Int {
        let parts = String(decoding: token, as: UTF8.self).split(separator: ":")
        guard parts.count == 3, let identity = UUID(uuidString: String(parts[0])),
              let tokenEpoch = Int(parts[1]), let value = Int(parts[2]) else {
            throw SyncStoreError.tokenExpired
        }
        guard identity == zoneIdentity else { throw SyncStoreError.zoneReplaced }
        guard tokenEpoch == epoch else { throw SyncStoreError.tokenExpired }
        return value
    }

    private func verifyAccount(_ expectedUserHash: String) throws {
        switch account {
        case .unavailable:
            throw SyncStoreError.offline(retryAfter: nil)
        case .available(let userHash):
            guard userHash == expectedUserHash else { throw SyncStoreError.accountChanged }
        }
    }

    private func changesLocked(since token: Data?, allowZoneCreation: Bool, expectedUserHash: String) throws
        -> (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data) {
        try count(.changes)
        if offline { throw SyncStoreError.offline(retryAfter: offlineRetryAfter) }
        try verifyAccount(expectedUserHash)
        if !zoneExists {
            guard token == nil, allowZoneCreation else { throw SyncStoreError.zoneMissing }
            zoneExists = true
        }
        guard let token = token else {
            var all: [SyncDocument] = []
            for key in entries.keys.sorted() {
                if let document = current(key) { all.append(document) }
            }
            return (changed: all, deleted: [], token: tokenData(), zoneIdentity: Data(zoneIdentity.uuidString.utf8))
        }
        let since = try position(of: token)
        var changed: [SyncDocument] = []
        for key in entries.keys.sorted() {
            if let entry = entries[key], entry.version > since, let document = current(key) {
                changed.append(document)
            }
        }
        var deleted: [String] = []
        for key in deletions.keys.sorted() {
            if let at = deletions[key], at > since { deleted.append(key) }
        }
        return (changed: changed, deleted: deleted, token: tokenData(), zoneIdentity: Data(zoneIdentity.uuidString.utf8))
    }

    private func saveLocked(_ document: SyncDocument, zoneIdentity expected: Data,
                            expectedUserHash: String) throws -> SyncSaveResult {
        savedKeyLog.append(document.key)
        try count(.save)
        if offline { throw SyncStoreError.offline(retryAfter: offlineRetryAfter) }
        try verifyAccount(expectedUserHash)
        if !zoneExists { throw SyncStoreError.zoneMissing }
        guard expected == Data(zoneIdentity.uuidString.utf8) else { throw SyncStoreError.zoneReplaced }
        if quotaFull { throw SyncStoreError.quotaExceeded }
        if var queue = interleaved[document.key], !queue.isEmpty {
            let other: SyncDocument = queue.removeFirst()
            interleaved[document.key] = queue
            _ = write(key: other.key, payload: other.payload, schema: other.schema)
        }
        if let server = current(document.key) {
            if server.tag != document.tag { return .conflict(server: server) }
        } else if document.tag != nil {
            throw SyncStoreError.failed
        }
        let newTag: Data = write(key: document.key, payload: document.payload, schema: document.schema)
        return SyncSaveResult.saved(tag: newTag)
    }

    private func deleteLocked(key: String, tag: Data?) throws {
        try count(.delete)
        if offline { throw SyncStoreError.offline(retryAfter: offlineRetryAfter) }
        if !zoneExists { throw SyncStoreError.zoneMissing }
        guard let server = current(key) else { return }
        if let tag = tag, tag != server.tag { throw SyncStoreError.failed }
        counter += 1
        entries[key] = nil
        deletions[key] = counter
    }
}
