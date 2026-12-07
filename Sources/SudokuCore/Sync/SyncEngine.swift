import Foundation

/// Why a pass that fetched and merged could not upload everything.
public enum SyncPendingReason: String, Hashable, Sendable {
    /// Network or service failure during upload.
    case offline
    /// The account's storage is full; uploads are not tried again by this engine instance (this launch).
    case quotaExceeded
    /// A document kept changing on the server for `SyncEngine.maxConflictRounds` rounds.
    case conflict
}

public enum SyncOutcome: Hashable, Sendable {
    /// Fetched, merged, and nothing is left to upload.
    case synced
    /// Fetched and merged; some uploads are still pending (`SyncState.pending`).
    case pending(SyncPendingReason)
    /// The fetch failed; nothing was merged. The next trigger retries.
    case offline
    /// A server retry-after has not passed yet; the store was not asked for changes.
    case deferred
    /// Signed out, restricted, or iCloud off for this app: no pass ran.
    case unavailable
    /// The caller passed `enabled: false` (the user's switch): no store call at all.
    case disabled
    /// Sync turned itself off, in this pass or earlier. The app shows the switch as off.
    case halted(SyncHalt)
    /// Another pass of this engine is running.
    case busy
}

/// What one pass returns.
public struct SyncPassResult: Hashable, Sendable {
    public var outcome: SyncOutcome
    /// The merged data (normalized) when the pass fetched; otherwise the local data exactly as given.
    public var snapshot: SyncSnapshot
    /// The bookkeeping to persist, after `snapshot` has been applied.
    public var state: SyncState
    /// True when `snapshot` differs from the (normalized) local data: there is something to apply.
    public var changedLocally: Bool
    /// Slot keys whose local save (not a tombstone) lost to a remote save or tombstone, sorted. The app copies
    /// each of these files to `sync-replaced/` before applying.
    public var replacedSlots: [String]
    /// Keys of the documents written to the server in this pass, in order.
    public var uploaded: [String]
    /// True when the pass fetched everything (first sync, expired token, or a newer build with blocked documents).
    public var fullFetch: Bool

    public init(outcome: SyncOutcome, snapshot: SyncSnapshot, state: SyncState, changedLocally: Bool = false,
                replacedSlots: [String] = [], uploaded: [String] = [], fullFetch: Bool = false) {
        self.outcome = outcome
        self.snapshot = snapshot
        self.state = state
        self.changedLocally = changedLocally
        self.replacedSlots = replacedSlots
        self.uploaded = uploaded
        self.fullFetch = fullFetch
    }
}

/// The sync pass of sync plan B4, against any `SyncStore`. Pure Foundation, no CloudKit; it reads and writes no
/// file: the caller passes the local data and the stored `SyncState` and gets the merged data and the new state.
///
/// One pass: fetch the documents changed since the stored token → merge each with the local data (`SyncMerge`) →
/// upload every document whose merged value differs from the server's copy, with its last change tag → on
/// "server record changed" merge with the returned copy and try again (bounded) → return token and tags.
///
/// Guarantees:
/// - A document with a newer `schema`, or one that does not decode completely, is not merged and never
///   overwritten; its key is remembered in `SyncState.blocked`.
/// - Nothing is ever deleted on the server, and the merged data is a join of local and remote (except a save
///   slot, where the later save or tombstone wins; the loser is reported in `replacedSlots`).
/// - A remote save that would replace the game on screen (`pinnedSlots`) is kept in `SyncState.held` instead.
/// - No timers and no triggers here: the caller decides when to run (and throttles).
public actor SyncEngine {
    /// Upload attempts per document and pass when the server's copy keeps changing.
    public static let maxConflictRounds: Int = 3
    /// A server retry-after is honoured up to this many seconds.
    public static let maxRetryAfter: Int = 3_600

    private let store: any SyncStore
    private var running: Bool = false
    /// Set by `quotaExceeded`: uploads are tried at most once per engine instance (per launch) while the account
    /// is full. Downloads continue.
    private var uploadsBlockedByQuota: Bool = false

    public init(store: any SyncStore) {
        self.store = store
    }

    /// Runs one pass.
    /// - Parameters:
    ///   - local: the local data now.
    ///   - state: the stored bookkeeping (`SyncState()` on a device that never synced).
    ///   - pinnedSlots: slot keys of games on screen; a remote save never replaces them in this pass.
    ///   - enabled: the user's switch. Off: nothing happens.
    ///   - now: unix seconds.
    public func run(local: SyncSnapshot, state: SyncState, pinnedSlots: Set<String> = [], enabled: Bool = true,
                    now: Int) async -> SyncPassResult {
        if !enabled {
            return SyncPassResult(outcome: .disabled, snapshot: local, state: state)
        }
        if let halt = state.halt {
            return SyncPassResult(outcome: .halted(halt), snapshot: local, state: state)
        }
        if running {
            return SyncPassResult(outcome: .busy, snapshot: local, state: state)
        }
        running = true
        let result: SyncPassResult = await pass(local: local, state: state, pinnedSlots: pinnedSlots, now: now)
        running = false
        return result
    }

    // MARK: - The pass

    private func pass(local: SyncSnapshot, state initial: SyncState, pinnedSlots: Set<String>,
                      now: Int) async -> SyncPassResult {
        var state: SyncState = initial

        // Account.
        switch await store.availability() {
        case .unavailable:
            return SyncPassResult(outcome: .unavailable, snapshot: local, state: initial)
        case .available(let userHash):
            if let knownUser = state.userHash, knownUser != userHash {
                state.halt = SyncHalt.accountChanged
                return SyncPassResult(outcome: .halted(.accountChanged), snapshot: local, state: state)
            }
            state.userHash = userHash
        }

        // Retry-after. A stamp further ahead than the longest honoured delay means the clock moved: ignore it.
        if let notBefore = state.retryNotBefore, now < notBefore, notBefore - now <= SyncEngine.maxRetryAfter {
            return SyncPassResult(outcome: .deferred, snapshot: local, state: state)
        }
        state.retryNotBefore = nil

        // A newer build may read what an older one had to block: look at everything again.
        if state.documentSchema < SyncDocuments.currentSchema {
            if !state.blocked.isEmpty {
                state.token = nil
                state.blocked = [:]
            }
        }
        state.documentSchema = max(state.documentSchema, SyncDocuments.currentSchema)

        var work: SyncSnapshot = local.normalized()
        let before: SyncSnapshot = work

        // Fetch.
        let fetched: (changed: [SyncDocument], deleted: [String], token: Data?)
        let fullFetch: Bool
        do {
            let answer = try await fetch(token: state.token)
            fetched = answer.changes
            fullFetch = answer.full
        } catch {
            return fetchFailed(error, local: local, work: work, state: state, now: now)
        }

        if fullFetch {
            // The answer is the whole zone: what is not in it is not on the server.
            var present: Set<String> = []
            for document in fetched.changed { present.insert(document.key) }
            for key in Array(state.known.keys) where !present.contains(key) { state.known[key] = nil }
            for key in Array(state.blocked.keys) where !present.contains(key) { state.blocked[key] = nil }
            for key in Array(state.held.keys) where !present.contains(key) { state.held[key] = nil }
        }
        for key in fetched.deleted {
            state.known[key] = nil
            state.blocked[key] = nil
            state.held[key] = nil
        }

        // Held documents come first, then what was fetched (a fetched copy of the same key is newer).
        var incoming: [String: SyncDocument] = [:]
        for (key, held) in state.held {
            incoming[key] = SyncDocument(key: key, payload: held.payload, schema: held.schema, tag: held.tag)
        }
        state.held = [:]
        for document in fetched.changed {
            incoming[document.key] = document
        }
        for key in incoming.keys.sorted() {
            if let document = incoming[key] {
                absorb(document, into: &work, state: &state, pinnedSlots: pinnedSlots)
            }
        }
        state.token = fetched.token

        // Upload.
        var uploaded: [String] = []
        var reason: SyncPendingReason? = nil
        if uploadsBlockedByQuota {
            reason = SyncPendingReason.quotaExceeded
        } else {
            rounds: for round in 0...SyncEngine.maxConflictRounds {
                let payloads: [String: Data] = SyncDocuments.payloads(of: work)
                var conflicted: Bool = false
                for key in payloads.keys.sorted() {
                    guard let payload = payloads[key] else { continue }
                    if state.blocked[key] != nil || state.held[key] != nil { continue }
                    let hash: String = SyncDocuments.fingerprint(payload)
                    if let known = state.known[key], known.hash == hash { continue }
                    if round == SyncEngine.maxConflictRounds {
                        reason = SyncPendingReason.conflict
                        continue
                    }
                    let document = SyncDocument(key: key, payload: payload, schema: SyncDocuments.currentSchema,
                                                tag: state.known[key]?.tag)
                    do {
                        let saved: SyncSaveResult = try await store.save(document)
                        switch saved {
                        case .saved(let tag):
                            state.known[key] = SyncKnownDocument(tag: tag, hash: hash)
                            uploaded.append(key)
                        case .conflict(let server):
                            conflicted = true
                            absorb(server, into: &work, state: &state, pinnedSlots: pinnedSlots)
                        }
                    } catch SyncStoreError.quotaExceeded {
                        uploadsBlockedByQuota = true
                        reason = SyncPendingReason.quotaExceeded
                        break rounds
                    } catch SyncStoreError.zoneMissing {
                        state.halt = SyncHalt.zoneDeleted
                        break rounds
                    } catch SyncStoreError.offline(let retryAfter) {
                        state.retryNotBefore = SyncEngine.notBefore(now: now, retryAfter: retryAfter)
                        reason = SyncPendingReason.offline
                        break rounds
                    } catch {
                        reason = SyncPendingReason.offline
                        break rounds
                    }
                }
                if !conflicted { break }
            }
        }

        // Result.
        state.tombstones = work.tombstones
        state.pending = SyncEngine.pendingKeys(of: work, state: state)

        var replaced: [String] = []
        for (slot, mine) in before.saves where !mine.isTombstone {
            if let merged = work.saves[slot], merged != mine { replaced.append(slot) }
        }
        replaced.sort()

        let outcome: SyncOutcome
        if let halt = state.halt {
            outcome = SyncOutcome.halted(halt)
        } else if state.pending.isEmpty {
            outcome = SyncOutcome.synced
        } else {
            outcome = SyncOutcome.pending(reason ?? SyncPendingReason.conflict)
        }
        return SyncPassResult(outcome: outcome, snapshot: work, state: state, changedLocally: work != before,
                              replacedSlots: replaced, uploaded: uploaded, fullFetch: fullFetch)
    }

    /// Changes since `token`; an expired token is answered by fetching everything, in the same pass.
    /// `full`: the answer is the whole zone.
    private func fetch(token: Data?) async throws
        -> (changes: (changed: [SyncDocument], deleted: [String], token: Data?), full: Bool) {
        do {
            let changes = try await store.changes(since: token)
            return (changes: changes, full: token == nil)
        } catch SyncStoreError.tokenExpired {
            let changes = try await store.changes(since: nil)
            return (changes: changes, full: true)
        }
    }

    private func fetchFailed(_ error: Error, local: SyncSnapshot, work: SyncSnapshot, state current: SyncState,
                             now: Int) -> SyncPassResult {
        var state: SyncState = current
        if let known = error as? SyncStoreError {
            switch known {
            case .zoneMissing:
                // Gone after this device had synced: the user deleted the data. No automatic re-upload.
                // (On a device that never synced, the store creates the zone; a failure there is just a failure.)
                if state.hasSynced {
                    state.halt = SyncHalt.zoneDeleted
                    return SyncPassResult(outcome: .halted(.zoneDeleted), snapshot: local, state: state)
                }
            case .offline(let retryAfter):
                state.retryNotBefore = SyncEngine.notBefore(now: now, retryAfter: retryAfter)
            case .quotaExceeded, .tokenExpired, .failed:
                break
            }
        }
        state.pending = SyncEngine.pendingKeys(of: work, state: state)
        return SyncPassResult(outcome: .offline, snapshot: local, state: state)
    }

    private static func notBefore(now: Int, retryAfter: Int?) -> Int? {
        guard let seconds = retryAfter, seconds > 0 else { return nil }
        return now + min(seconds, SyncEngine.maxRetryAfter)
    }

    /// Keys whose local value differs from the server's last known copy and may be uploaded.
    private static func pendingKeys(of snapshot: SyncSnapshot, state: SyncState) -> [String] {
        var result: [String] = []
        for (key, payload) in SyncDocuments.payloads(of: snapshot) {
            if state.blocked[key] != nil || state.held[key] != nil { continue }
            if let known = state.known[key], known.hash == SyncDocuments.fingerprint(payload) { continue }
            result.append(key)
        }
        result.sort()
        return result
    }

    /// Takes one server document: blocks it when this build cannot read it, holds it when it would replace a
    /// game on screen, and otherwise merges it into `work` and records its tag.
    private func absorb(_ document: SyncDocument, into work: inout SyncSnapshot, state: inout SyncState,
                        pinnedSlots: Set<String>) {
        let key: String = document.key
        guard let kind = SyncDocuments.kind(of: key) else { return }
        guard document.schema <= SyncDocuments.currentSchema,
              let content = SyncDocuments.decode(kind, key: key, payload: document.payload) else {
            state.blocked[key] = document.schema
            state.known[key] = nil
            state.held[key] = nil
            return
        }
        state.blocked[key] = nil
        if case .save(let slot, let remote) = content, pinnedSlots.contains(slot) {
            var localWins: Bool = false
            if let mine = work.saves[slot] {
                localWins = SyncMerge.saveSlot(mine, remote) == mine
            }
            if !localWins {
                state.held[key] = SyncHeldDocument(payload: document.payload, schema: document.schema,
                                                   tag: document.tag)
                return
            }
        }
        state.held[key] = nil
        work.absorb(content)
        state.known[key] = SyncKnownDocument(tag: document.tag,
                                             hash: SyncDocuments.fingerprint(SyncDocuments.encode(content)))
    }
}
