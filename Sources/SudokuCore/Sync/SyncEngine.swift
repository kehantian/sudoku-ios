import Foundation

/// Why a pass that fetched and merged could not upload everything.
public enum SyncPendingReason: String, Hashable, Sendable {
    /// Network or service failure during upload.
    case offline
    /// The account's storage is full; uploads are not tried again by this engine instance (this launch).
    case quotaExceeded
    /// A document kept changing on the server for `SyncEngine.maxConflictRounds` rounds.
    case conflict
    /// Local data exceeds the supported sync bounds and cannot be uploaded.
    case invalidLocalData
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
    /// Sync is off or this pass belongs to a superseded session.
    case disabled
    /// Sync turned itself off, in this pass or earlier. The app shows the switch as off.
    case halted(SyncHalt)
    /// Another pass of this engine is running.
    case busy
    /// The local apply checkpoint failed. A later pass fetches the changes again.
    case applyFailed
}

/// What one pass returns.
public struct SyncPassResult: Hashable, Sendable {
    public var outcome: SyncOutcome
    /// The snapshot from the last successful apply checkpoint, or the initial local snapshot.
    public var snapshot: SyncSnapshot
    private let state: SyncState
    fileprivate var session: SyncSession? = nil
    fileprivate var basePassRevision: UUID? = nil
    /// True when a successful checkpoint changed the normalized local data.
    public var changedLocally: Bool
    /// Sorted slot keys whose local saves were backed up and replaced at successful checkpoints.
    public var replacedSlots: [String]
    /// Keys of the documents written to the server in this pass, in order.
    public var uploaded: [String]
    /// True when the pass fetched the whole zone.
    public var fullFetch: Bool

    public init(outcome: SyncOutcome, snapshot: SyncSnapshot, state: SyncState, changedLocally: Bool = false,
                replacedSlots: [String] = [], uploaded: [String] = [], fullFetch: Bool = false) {
        self.outcome = outcome
        self.snapshot = snapshot
        self.state = state
        self.basePassRevision = state.passRevision
        self.changedLocally = changedLocally
        self.replacedSlots = replacedSlots
        self.uploaded = uploaded
        self.fullFetch = fullFetch
    }

    /// Save this bookkeeping while serializing access to local state. Keep tombstones, slot suspensions and
    /// recovery requests made after the last checkpoint.
    public func stateForPersistence(current: SyncState) -> SyncState {
        if outcome == .busy || outcome == .disabled || outcome == .unavailable { return current }
        guard state.sessionID == current.sessionID else { return current }
        if let session, !session.isCurrentPass(state.passRevision) { return current }
        guard current.passRevision == state.passRevision || current.passRevision == basePassRevision else {
            return current
        }
        var result = state
        result.tombstones = current.tombstones
        for slot in current.suspendedSlots {
            result.suspendSync(forSlot: slot)
        }
        let recoveryRequested = state.recoveryRequest != current.recoveryRequest
        if recoveryRequested {
            result.preserveRecoveryRequest(from: current)
        }
        if recoveryRequested || outcome == .applyFailed {
            result.historyBacklog = SyncDocuments.canonicalHistory(result.historyBacklog + current.historyBacklog)
        }
        return result
    }
}

private struct SyncSessionEnded: Error {}

/// Shared by the engine and the local-store executor. Invalidation and the synchronous commit are serialized.
fileprivate final class SyncSession: @unchecked Sendable, Hashable {
    let id: UUID?
    private let lock = NSLock()
    private var active = true
    private var currentPass: UUID?

    init(id: UUID?) { self.id = id }

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func beginPass(_ revision: UUID) {
        lock.lock()
        defer { lock.unlock() }
        currentPass = revision
    }

    func isCurrentPass(_ revision: UUID?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active && revision != nil && currentPass == revision
    }

    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        active = false
        currentPass = nil
    }

    func check(pass revision: UUID? = nil) throws {
        lock.lock()
        defer { lock.unlock() }
        guard active else { throw SyncSessionEnded() }
        if let revision, currentPass != revision {
            throw SyncSessionEnded()
        }
    }

    func commit<T>(pass revision: UUID, _ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        guard active, currentPass == revision else { throw SyncSessionEnded() }
        return try body()
    }

    static func == (lhs: SyncSession, rhs: SyncSession) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

private struct SyncRecoveryRequired: Error {
    let snapshot: SyncSnapshot
    let state: SyncState
}

/// A local apply checkpoint before upload, including conflict retries. Call `apply` on the isolation domain
/// that owns the local stores, with freshly read data, tombstones and pins. Serialize those reads and the commit
/// with gameplay mutations.
public struct SyncApplyCheckpoint: Sendable {
    fileprivate let remote: SyncSnapshot
    fileprivate let historyBacklog: [HistoryRecord]
    fileprivate let userHash: String?
    fileprivate let zoneIdentity: Data
    fileprivate let recoveryRequest: UUID?
    fileprivate let resolvedSlots: Set<String>
    fileprivate let session: SyncSession
    fileprivate let passRevision: UUID
    fileprivate let basePassRevision: UUID?

    /// Pass the original readable disk saves as `current.saves` so files hidden by tombstones can be backed up.
    /// The synchronous commit must confirm backups of the listed slots before replacing them. Persist the
    /// supplied state before applying. It records the fetched zone and displaced history while keeping the
    /// previous change token. Update local tombstones when applying the snapshot. Throw on failure and return
    /// the actual snapshot on success, including any slot retirements and their tombstones. Propagate errors
    /// from this checkpoint so a recovery request can restart the fetch.
    public func apply(current: SyncSnapshot, state: SyncState, pinnedSlots: Set<String>,
                      commit: (SyncSnapshot, [String], SyncState) throws -> SyncSnapshot)
        throws -> SyncAppliedCheckpoint {
        try session.check(pass: passRevision)
        guard state.sessionID == session.id,
              state.passRevision == basePassRevision || state.passRevision == passRevision else {
            throw SyncSessionEnded()
        }
        if state.recoveryRequest != recoveryRequest {
            throw SyncRecoveryRequired(snapshot: current, state: state)
        }
        let resolved = resolvedSlots.filter { slot in
            (current.saves[slot]?.updatedAt ?? 0) < SyncedSave.maxStamp
                && (state.tombstones[slot] ?? 0) < SyncedSave.maxStamp
        }
        var activeSuspended = state.suspendedSlots
        activeSuspended.subtract(resolved)
        var before = current
        let activeTombstones = state.tombstones.filter { !activeSuspended.contains($0.key) }
        before.saves = SyncSnapshot.saves(live: current.saves, tombstones: activeTombstones)
        let local = current.normalized()
        var incoming = remote
        for slot in activeSuspended {
            incoming.saves[slot] = nil
        }
        var held: Set<String> = []
        for (slot, theirs) in incoming.saves where pinnedSlots.contains(slot) {
            if let ours = before.saves[slot], SyncMerge.saveSlot(ours, theirs) == ours { continue }
            incoming.saves[slot] = nil
            held.insert(slot)
        }
        before.history.append(contentsOf: historyBacklog)
        let proposed = before.merging(incoming)
        let replaced = current.saves.keys.filter { slot in
            guard let ours = current.saves[slot], !ours.isTombstone else { return false }
            return proposed.saves[slot] != ours
        }.sorted()
        let retained = Set(proposed.history.map(\.syncID))
        let backlog = SyncDocuments.canonicalHistory(before.history.filter { !retained.contains($0.syncID) })
        var staged = state
        staged.passRevision = passRevision
        staged.recordZoneFetch(identity: zoneIdentity)
        staged.userHash = userHash
        staged.historyBacklog = backlog
        staged.suspendedSlots = activeSuspended
        staged.suspendedZoneIdentity = activeSuspended.isEmpty ? nil : zoneIdentity
        let committed = try session.commit(pass: passRevision) { try commit(proposed, replaced, staged) }
        let actual = committed.normalized()
        return SyncAppliedCheckpoint(snapshot: actual, held: held, replacedSlots: replaced,
                                     changedLocally: actual != local, historyBacklog: backlog,
                                     suspendedSlots: activeSuspended)
    }
}

/// Confirmation from the local checkpoint. Created by `SyncApplyCheckpoint.apply` after its commit succeeds.
public struct SyncAppliedCheckpoint: Sendable {
    fileprivate let snapshot: SyncSnapshot
    fileprivate let held: Set<String>
    fileprivate let replacedSlots: [String]
    fileprivate let changedLocally: Bool
    fileprivate let historyBacklog: [HistoryRecord]
    fileprivate let suspendedSlots: Set<String>
}

/// The sync pass of sync plan B4, against any `SyncStore`. The engine reads and writes no files.
///
/// One pass: fetch changes → reconcile and apply at a local checkpoint → upload with change tags → apply any
/// returned server conflicts at another checkpoint before retrying (bounded) → return token and tags.
///
/// Guarantees:
/// - A document with an unsupported `schema`, or one that does not decode completely, is not merged and never
///   overwritten; its key is remembered in `SyncState.blocked`.
/// - The merged data is a join of local and remote, with bounded history and the later save or tombstone per slot.
/// - A remote save that would replace the game on screen at a checkpoint is kept in `SyncState.held`.
/// - No timers and no triggers here: the caller decides when to run (and throttles).
public actor SyncEngine {
    /// Upload attempts per document and pass when the server's copy keeps changing.
    public static let maxConflictRounds: Int = 3
    /// A server retry-after is honoured up to this many seconds.
    public static let maxRetryAfter: Int = 3_600

    private let store: any SyncStore
    private var running: Bool = false
    private var session: SyncSession?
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
    ///   - enabled: the user's switch. Pass false to stop the current session, even during an in-flight pass.
    ///   - now: unix seconds.
    ///   - apply: reads and commits against the current local stores at each checkpoint.
    public func run(local: SyncSnapshot, state: SyncState, enabled: Bool = true, now: Int,
                    apply: @Sendable (SyncApplyCheckpoint) async throws -> SyncAppliedCheckpoint) async
        -> SyncPassResult {
        if let active = session, !enabled || active.id != state.sessionID {
            active.invalidate()
            session = nil
        }
        guard enabled else {
            return SyncPassResult(outcome: .disabled, snapshot: local, state: state)
        }
        if let halt = state.halt {
            return SyncPassResult(outcome: .halted(halt), snapshot: local, state: state)
        }
        if running {
            return SyncPassResult(outcome: .busy, snapshot: local, state: state)
        }
        let active = session ?? SyncSession(id: state.sessionID)
        session = active
        running = true
        defer { running = false }
        let passRevision = UUID()
        let basePassRevision = state.passRevision
        active.beginPass(passRevision)
        do {
            var result = try await pass(local: local, state: state, now: now, session: active,
                                        passRevision: passRevision, basePassRevision: basePassRevision,
                                        apply: apply)
            try active.check(pass: passRevision)
            result.session = active
            result.basePassRevision = basePassRevision
            return result
        } catch {
            return SyncPassResult(outcome: .disabled, snapshot: local, state: state)
        }
    }

    // MARK: - The pass

    private func pass(local: SyncSnapshot, state initial: SyncState, now: Int, session: SyncSession,
                      passRevision: UUID, basePassRevision: UUID?, canRestartForRecovery: Bool = true,
                      apply: @Sendable (SyncApplyCheckpoint) async throws -> SyncAppliedCheckpoint) async
        throws -> SyncPassResult {
        var state: SyncState = initial
        let initialUserHash = initial.userHash
        state.passRevision = passRevision

        // Account.
        let availability = await store.availability()
        try session.check(pass: passRevision)
        let authorizedUser: String
        switch availability {
        case .unavailable:
            return SyncPassResult(outcome: .unavailable, snapshot: local, state: initial)
        case .available(let userHash):
            if let knownUser = state.userHash, knownUser != userHash {
                state.halt = SyncHalt.accountChanged
                return SyncPassResult(outcome: .halted(.accountChanged), snapshot: local, state: state)
            }
            authorizedUser = userHash
            state.userHash = userHash
        }

        // Retry-after. A stamp further ahead than the longest honoured delay means the clock moved: ignore it.
        if let notBefore = state.retryNotBefore, now < notBefore, notBefore - now <= SyncEngine.maxRetryAfter {
            return SyncPassResult(outcome: .deferred, snapshot: local, state: state)
        }
        state.retryNotBefore = nil

        // A newer build may read what an older one had to block: look at everything again.
        if state.documentSchema < SyncDocuments.currentSchema && !state.blocked.isEmpty {
            state.token = nil
        }
        state.documentSchema = max(state.documentSchema, SyncDocuments.currentSchema)

        // Older bookkeeping can show a previous sync without identifying its zone. Re-enable is required
        // before merging into a zone whose continuity this device cannot verify.
        if state.hasSynced && state.zoneIdentity == nil {
            return fetchFailed(SyncStoreError.zoneReplaced, local: local, state: state, now: now)
        }

        // Fetch.
        let fetched: (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data)
        let fullFetch: Bool
        do {
            let answer = try await fetch(token: state.token, allowZoneCreation: !state.hasSynced,
                                         expectedUserHash: authorizedUser, session: session,
                                         passRevision: passRevision)
            fetched = answer.changes
            fullFetch = answer.full
            if let knownZone = state.zoneIdentity, knownZone != fetched.zoneIdentity {
                throw SyncStoreError.zoneReplaced
            }
        } catch {
            try session.check(pass: passRevision)
            if error as? SyncStoreError == .accountChanged {
                state.userHash = initialUserHash
            }
            return fetchFailed(error, local: local, state: state, now: now)
        }
        try session.check(pass: passRevision)
        state.recordZoneFetch(identity: fetched.zoneIdentity)
        let beforeFetch = state

        let initialSuspended = state.suspendedSlots
        var resolvedSlots: Set<String> = []
        if let suspendedZone = state.suspendedZoneIdentity, suspendedZone != fetched.zoneIdentity {
            resolvedSlots = initialSuspended
            state.suspendedSlots = []
            state.suspendedZoneIdentity = nil
        } else if !state.suspendedSlots.isEmpty && state.suspendedZoneIdentity == nil {
            state.suspendedZoneIdentity = fetched.zoneIdentity
        }

        if fullFetch {
            // The answer is the whole zone: what is not in it is not on the server.
            var present: Set<String> = []
            for document in fetched.changed { present.insert(document.key) }
            for key in Array(state.known.keys) where !present.contains(key) { state.known[key] = nil }
            for key in Array(state.blocked.keys) where !present.contains(key) { state.blocked[key] = nil }
            for key in Array(state.held.keys) where !present.contains(key) { state.held[key] = nil }
            if !present.contains(SyncDocuments.infiniteKey) { state.serverInfinite = nil }
        }
        for key in fetched.deleted {
            state.known[key] = nil
            state.blocked[key] = nil
            state.held[key] = nil
            if key == SyncDocuments.infiniteKey { state.serverInfinite = nil }
        }

        var incoming: [String: SyncDocument] = [:]
        for document in fetched.changed {
            incoming[document.key] = document
        }
        if !state.suspendedSlots.isEmpty {
            for slot in state.suspendedSlots {
                if (local.saves[slot]?.updatedAt ?? 0) >= SyncedSave.maxStamp { continue }
                let key = SyncDocuments.saveKey(slot: slot)
                if let document = incoming[key] {
                    if document.schema == SyncDocuments.currentSchema,
                       let content = SyncDocuments.decode(.save(slot: slot), key: key, payload: document.payload,
                                                          now: now),
                       case .save(_, let entry) = content,
                       entry.updatedAt < SyncedSave.maxStamp {
                        resolvedSlots.insert(slot)
                    }
                } else if fullFetch || fetched.deleted.contains(key) {
                    resolvedSlots.insert(slot)
                }
            }
            state.suspendedSlots.subtract(resolvedSlots)
            if state.suspendedSlots.isEmpty {
                state.suspendedZoneIdentity = nil
            }
        }
        state.token = fetched.token

        // Reconcile once for the fetched data, then again for each batch of conflicts.
        var work = local
        var uploaded: [String] = []
        var replaced: Set<String> = []
        var changedLocally = false
        var history: [HistoryRecord] = []
        var serverHistory: Set<String> = []
        var payloads: [String: Data] = [:]
        var invalidKeys: Set<String> = []
        var reason: SyncPendingReason? = nil
        rounds: for round in 0...SyncEngine.maxConflictRounds {
            for (key, held) in state.held where incoming[key] == nil {
                if case .save(let slot) = SyncDocuments.kind(of: key), state.suspendedSlots.contains(slot) {
                    state.held[key] = nil
                    continue
                }
                incoming[key] = SyncDocument(key: key, payload: held.payload, schema: held.schema, tag: held.tag)
            }
            var remote = SyncSnapshot()
            for document in incoming.values {
                guard let content = read(document, state: &state, now: now) else { continue }
                remote.absorb(content)
                if case .history = content { serverHistory.insert(document.key) }
            }

            let applied: SyncAppliedCheckpoint
            try session.check(pass: passRevision)
            do {
                applied = try await apply(SyncApplyCheckpoint(remote: remote, historyBacklog: state.historyBacklog,
                                                              userHash: state.userHash,
                                                              zoneIdentity: fetched.zoneIdentity,
                                                              recoveryRequest: state.recoveryRequest,
                                                              resolvedSlots: round == 0 ? resolvedSlots : [],
                                                              session: session,
                                                              passRevision: passRevision,
                                                              basePassRevision: basePassRevision))
            } catch let ended as SyncSessionEnded {
                throw ended
            } catch let recovery as SyncRecoveryRequired {
                try session.check(pass: passRevision)
                var restart = recovery.state
                restart.passRevision = passRevision
                if restart.zoneIdentity == nil {
                    restart.recordZoneFetch(identity: fetched.zoneIdentity)
                    restart.userHash = state.userHash
                }
                guard canRestartForRecovery else {
                    return SyncPassResult(outcome: .applyFailed, snapshot: recovery.snapshot, state: restart,
                                          changedLocally: changedLocally, replacedSlots: replaced.sorted(),
                                          uploaded: uploaded, fullFetch: fullFetch)
                }
                var result = try await pass(local: recovery.snapshot, state: restart, now: now, session: session,
                                            passRevision: passRevision, basePassRevision: basePassRevision,
                                            canRestartForRecovery: false, apply: apply)
                result.changedLocally = changedLocally || result.changedLocally
                result.replacedSlots = replaced.union(result.replacedSlots).sorted()
                result.uploaded = uploaded + result.uploaded
                result.fullFetch = fullFetch || result.fullFetch
                return result
            } catch {
                // Keep the fetch unacknowledged so unapplied changes are delivered again.
                var retryState = beforeFetch
                retryState.tombstones = state.tombstones
                retryState.suspendedSlots = round == 0 ? beforeFetch.suspendedSlots : state.suspendedSlots
                retryState.suspendedZoneIdentity = round == 0 ? beforeFetch.suspendedZoneIdentity
                                                              : state.suspendedZoneIdentity
                retryState.historyBacklog = state.historyBacklog
                return SyncPassResult(outcome: .applyFailed, snapshot: work, state: retryState,
                                      changedLocally: changedLocally, replacedSlots: replaced.sorted(),
                                      uploaded: uploaded, fullFetch: fullFetch)
            }
            for slot in applied.held {
                let key = SyncDocuments.saveKey(slot: slot)
                if let document = incoming[key] {
                    state.held[key] = SyncHeldDocument(payload: document.payload, schema: document.schema,
                                                       tag: document.tag)
                }
            }
            incoming = [:]
            work = applied.snapshot
            state.suspendedSlots.formUnion(applied.suspendedSlots)
            for slot in state.suspendedSlots {
                state.suspendSync(forSlot: slot)
            }
            state.suspendedZoneIdentity = state.suspendedSlots.isEmpty ? nil : fetched.zoneIdentity
            state.tombstones = work.tombstones.filter { !state.suspendedSlots.contains($0.key) }
            state.historyBacklog = applied.historyBacklog
            changedLocally = changedLocally || applied.changedLocally
            replaced.formUnion(applied.replacedSlots)

            // Carry each retained month through retries, including rows outside the global local cap.
            let months = SyncDocuments.retainedHistoryMonths(history + remote.history + work.history
                                                            + state.historyBacklog)
            history = months.values.flatMap { $0 }
            var upload = work
            upload.history = history
            for slot in state.suspendedSlots {
                upload.saves[slot] = nil
            }
            let encoded = SyncDocuments.encodedPayloads(of: upload, preservingInfinite: state.serverInfinite)
            payloads = encoded.payloads
            invalidKeys = encoded.invalidKeys
            let localHistory = SyncDocuments.historyPayloads(work.history)
            for (key, payload) in localHistory {
                if let full = payloads[key], state.known[key]?.hash == SyncDocuments.fingerprint(full) {
                    state.known[key]?.localHistoryHash = SyncDocuments.fingerprint(payload)
                }
            }

            let pendingUploads = SyncEngine.pendingKeys(payloads, state: state)
            if uploadsBlockedByQuota {
                if !pendingUploads.isEmpty { reason = .quotaExceeded }
                break
            }
            if round == SyncEngine.maxConflictRounds {
                if !pendingUploads.isEmpty { reason = .conflict }
                break
            }
            for key in pendingUploads {
                guard let payload = payloads[key] else { continue }
                let hash = SyncDocuments.fingerprint(payload)
                // A capped local month may be missing older server rows. Without the full server copy,
                // use insert-only so an existing document comes back as a conflict for the next checkpoint.
                let isHistory = key.hasPrefix(SyncDocuments.historyPrefix)
                let tag = isHistory && !serverHistory.contains(key) ? nil : state.known[key]?.tag
                let document = SyncDocument(key: key, payload: payload, schema: SyncDocuments.currentSchema, tag: tag)
                try session.check(pass: passRevision)
                do {
                    switch try await store.save(document, zoneIdentity: fetched.zoneIdentity,
                                                expectedUserHash: authorizedUser) {
                    case .saved(let tag):
                        state.known[key] = SyncKnownDocument(tag: tag, hash: hash)
                        if isHistory {
                            serverHistory.insert(key)
                            state.known[key]?.localHistoryHash = localHistory[key].map(SyncDocuments.fingerprint)
                        } else if key == SyncDocuments.infiniteKey, let savedInfinite = encoded.infinite {
                            state.serverInfinite = savedInfinite
                        }
                        uploaded.append(key)
                    case .conflict(let server):
                        incoming[key] = server
                    }
                } catch SyncStoreError.quotaExceeded {
                    try session.check(pass: passRevision)
                    uploadsBlockedByQuota = true
                    reason = .quotaExceeded
                    break rounds
                } catch SyncStoreError.accountChanged {
                    state.halt = .accountChanged
                    break rounds
                } catch SyncStoreError.zoneMissing, SyncStoreError.zoneReplaced {
                    state.halt = .zoneDeleted
                    break rounds
                } catch SyncStoreError.offline(let retryAfter) {
                    state.retryNotBefore = SyncEngine.notBefore(now: now, retryAfter: retryAfter)
                    reason = .offline
                    break rounds
                } catch {
                    reason = .offline
                    break rounds
                }
            }
            if incoming.isEmpty { break }
        }

        // Confirm the exact capped payload used for upload, including the month cutoff.
        let confirmedMonths: Set<String> = Set(payloads.compactMap { key, payload in
            key.hasPrefix(SyncDocuments.historyPrefix) && state.known[key]?.hash == SyncDocuments.fingerprint(payload)
                ? key : nil
        })
        state.historyBacklog.removeAll { record in
            confirmedMonths.contains(SyncDocuments.historyKey(endedAt: record.endedAt))
        }
        state.pending = SyncEngine.pendingKeys(payloads, invalidKeys: invalidKeys, state: state)

        let outcome: SyncOutcome
        if let halt = state.halt {
            outcome = SyncOutcome.halted(halt)
        } else if state.pending.isEmpty {
            outcome = SyncOutcome.synced
        } else {
            let fallback: SyncPendingReason = invalidKeys.isEmpty ? .conflict : .invalidLocalData
            outcome = SyncOutcome.pending(reason ?? fallback)
        }
        return SyncPassResult(outcome: outcome, snapshot: work, state: state, changedLocally: changedLocally,
                              replacedSlots: replaced.sorted(), uploaded: uploaded, fullFetch: fullFetch)
    }

    /// Changes since `token`; an expired token is answered by fetching everything, in the same pass.
    /// `full`: the answer is the whole zone.
    private func fetch(token: Data?, allowZoneCreation: Bool, expectedUserHash: String,
                       session: SyncSession, passRevision: UUID) async throws
        -> (changes: (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data), full: Bool) {
        do {
            let changes = try await store.changes(since: token, allowZoneCreation: allowZoneCreation,
                                                  expectedUserHash: expectedUserHash)
            return (changes: changes, full: token == nil)
        } catch SyncStoreError.tokenExpired {
            try session.check(pass: passRevision)
            let changes = try await store.changes(since: nil, allowZoneCreation: false,
                                                  expectedUserHash: expectedUserHash)
            return (changes: changes, full: true)
        }
    }

    private func fetchFailed(_ error: Error, local: SyncSnapshot, state current: SyncState,
                             now: Int) -> SyncPassResult {
        var state: SyncState = current
        if let known = error as? SyncStoreError {
            switch known {
            case .accountChanged:
                state.halt = SyncHalt.accountChanged
                return SyncPassResult(outcome: .halted(.accountChanged), snapshot: local, state: state)
            case .zoneMissing, .zoneReplaced:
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
        var upload = local
        for slot in state.suspendedSlots {
            upload.saves[slot] = nil
        }
        upload.history.append(contentsOf: state.historyBacklog)
        let encoded = SyncDocuments.encodedPayloads(of: upload, preservingInfinite: state.serverInfinite)
        state.pending = SyncEngine.pendingKeys(encoded.payloads, invalidKeys: encoded.invalidKeys, state: state)
        return SyncPassResult(outcome: .offline, snapshot: local, state: state)
    }

    private static func notBefore(now: Int, retryAfter: Int?) -> Int? {
        guard let seconds = retryAfter, seconds > 0 else { return nil }
        return now + min(seconds, SyncEngine.maxRetryAfter)
    }

    /// Keys whose local value differs from the server's last known copy and may be uploaded.
    private static func pendingKeys(_ payloads: [String: Data], invalidKeys: Set<String> = [],
                                    state: SyncState) -> [String] {
        var result: Set<String> = invalidKeys
        for (key, payload) in payloads {
            if state.blocked[key] != nil || state.held[key] != nil { continue }
            let hash = SyncDocuments.fingerprint(payload)
            if let known = state.known[key], known.hash == hash || known.localHistoryHash == hash { continue }
            result.insert(key)
        }
        return result.sorted()
    }

    /// A server document either decodes completely or is blocked from future uploads.
    private func read(_ document: SyncDocument, state: inout SyncState, now: Int) -> SyncContent? {
        let key: String = document.key
        guard let kind = SyncDocuments.kind(of: key) else { return nil }
        if case .save(let slot) = kind, state.suspendedSlots.contains(slot) {
            state.held[key] = nil
            return nil
        }
        state.held[key] = nil
        guard document.schema == SyncDocuments.currentSchema,
              let content = SyncDocuments.decode(kind, key: key, payload: document.payload, now: now) else {
            state.blocked[key] = document.schema
            state.known[key] = nil
            return nil
        }
        state.blocked[key] = nil
        state.known[key] = SyncKnownDocument(tag: document.tag,
                                             hash: SyncDocuments.fingerprint(SyncDocuments.encode(content)))
        if case .infinite(let progress) = content {
            state.serverInfinite = progress
        }
        return content
    }
}
