import Foundation

/// Why a pass that fetched and exchanged did not leave every document equal on both sides (Y2 redesign §3.1, §3.3).
/// Never shown in the UI (B4, Q9); only `.conflict` asks the caller for an immediate second pass.
public enum SyncPendingReason: String, Hashable, Sendable {
    /// Network or service failure during upload (`SyncPassResult.retryAfter` may name a delay).
    case offline
    /// The account's storage is full: uploads are not tried again by this engine instance (this launch).
    case quotaExceeded
    /// The server copy of an upload changed after it was read (or an upload did not carry the tag read in this pass).
    /// Run one more whole pass at once (`SyncEngine.runResolvingConflict`); anything still pending waits for the
    /// next trigger.
    case conflict
    /// A local document holds a number outside §6 or exceeds its byte cap (`SyncSkip.invalidLocal`): it is not
    /// uploaded until the local data changes.
    case invalidLocalData
    /// A document was skipped whole because one side could not be read (`SyncSkip.unreadableServer`,
    /// `.unreadableLocal`) or a document it depends on was skipped (`.prerequisiteSkipped`). A pass is `.synced` only
    /// with nothing skipped (§3.1).
    case skippedDocuments
}

/// How a pass ended (Y2 redesign §3.1 step E).
public enum SyncOutcome: Hashable, Sendable {
    /// Every document is equal on both sides: no error, no conflict, nothing skipped.
    case synced
    /// Fetched and exchanged; some documents still differ (see the reason).
    case pending(SyncPendingReason)
    /// The fetch failed: nothing was read or written. The next trigger retries (`SyncPassResult.retryAfter`).
    case offline
    /// Signed out, restricted, or iCloud off for this app. Any documents already fetched were discarded.
    case unavailable
    /// The pass was cancelled (sync turned off): from that point on nothing was exchanged or uploaded. One upload
    /// already in flight may have finished (N4).
    case disabled
    /// Sync turned itself off, in this pass or earlier (`SyncState.halt`). The app shows the switch as off.
    case halted(SyncHalt)
    /// The exchange step (step C) threw: no upload was attempted. The next pass starts from scratch.
    case applyFailed
    /// The account binding learned in step B could not be saved (the `checkpoint` step threw, M-01 / DATA-01):
    /// nothing was applied locally and nothing was uploaded. The next pass starts from scratch.
    case checkpointFailed
}

/// What one pass returns (Y2 redesign §3.1 step E). Nothing about the server is in it except the keys of this pass.
public struct SyncPassResult: Hashable, Sendable {
    public var outcome: SyncOutcome
    /// The state to persist in `sync/state.json` (the 4 fields of §3.6).
    public var state: SyncState
    /// Keys written to the server in this pass, in order.
    public var uploaded: [String]
    /// Keys whose upload met a changed server copy (or was not sent because it did not carry the tag read in this
    /// pass): still pending.
    public var conflicted: [String]
    /// Documents skipped whole by the exchange step, by key (`SyncExchangeResult.skipped`).
    public var skipped: [String: SyncSkip]
    /// Seconds the server asked to wait before the next request (`.offline` fetch or upload), at most
    /// `SyncEngine.maxRetryAfter`; nil when it named none. Kept in memory by the caller only (§9).
    public var retryAfter: Int?

    public init(outcome: SyncOutcome, state: SyncState, uploaded: [String] = [], conflicted: [String] = [],
                skipped: [String: SyncSkip] = [:], retryAfter: Int? = nil) {
        self.outcome = outcome
        self.state = state
        self.uploaded = uploaded
        self.conflicted = conflicted
        self.skipped = skipped
        self.retryAfter = retryAfter
    }
}

/// One sync pass against a `SyncStore` (Y2 redesign §3.1):
///
/// ```
/// A  availability()                          unavailable → stop; another account than state.userHash → halt
/// B  fetchAll(createZone: !state.hasSynced)  every document with its tag; zone missing after a sync → halt
/// B1 checkpoint(state)                       only when B bound the account (userHash / hasSynced new): the caller
///                                            makes the binding durable; a throw stops the pass (nothing applied)
/// B2 availability() again                    unavailable → stop; another account → halt (nothing applied)
/// C  exchange(documents) -> SyncExchangeResult   the caller reads its stores, plans, writes local files
/// D  save every upload (it carries the tag read in B)
///      saved → done · conflict → key stays pending · quota / offline / account / zone → stop
/// E  SyncPassResult
/// ```
///
/// Stateless: nothing about the server survives a pass, so an interrupted, failed or cancelled pass leaves nothing to
/// repair. No loop inside a pass and no clock. The only memory of the engine instance is the quota flag (B4: uploads
/// are tried at most once per launch while the account is full). One store and one engine serve one account: after
/// `SyncState.resetForEnable()` the caller makes new ones (§11 Y3b).
///
/// Cancellation (sync turned off, §7 "Toggle off during a pass"): the engine checks `Task.isCancelled` before each
/// step and before each upload; a cancelled pass returns `.disabled`. The caller's exchange step re-checks its own
/// switch and throws `CancellationError` to stop there.
public actor SyncEngine {
    /// A server retry-after is passed on up to this many seconds.
    public static let maxRetryAfter: Int = 3_600

    private let store: any SyncStore
    /// Set by `quotaExceeded`: uploads are not tried again by this engine instance while downloads continue.
    private var uploadsBlockedByQuota: Bool = false

    public init(store: any SyncStore) {
        self.store = store
    }

    /// Runs one pass.
    /// - Parameters:
    ///   - state: the persisted `sync/state.json` (`SyncState()` on a device that never synced).
    ///   - checkpoint: step B1 (M-01 / DATA-01), called at most once, after a successful fetch that bound the account
    ///     (`userHash` or `hasSynced` differ from `state`), with the state to keep. It returns only once that state is
    ///     durable (written to disk): a later launch, on whatever account, must see this binding before it can see any
    ///     data of this account. It throws when the write failed (`.checkpointFailed`), or `CancellationError` when
    ///     sync was turned off (`.disabled`); either way nothing is applied or uploaded.
    ///   - exchange: step C, called at most once, with every document of the zone as fetched in step B. It reads the
    ///     local stores as they are now, plans with `SyncPlanner.plan(local:server:pinnedSlots:)` against exactly
    ///     these documents, backs up and writes local files, and returns the plan's `exchangeResult`. It throws to
    ///     report a failed local apply (`.applyFailed`), or `CancellationError` when sync was turned off (`.disabled`).
    public func run(state: SyncState,
                    checkpoint: @Sendable (SyncState) async throws -> Void,
                    exchange: @Sendable ([SyncDocument]) async throws -> SyncExchangeResult) async -> SyncPassResult {
        var state: SyncState = state
        if let halt = state.halt {
            return SyncPassResult(outcome: SyncOutcome.halted(halt), state: state)
        }
        if Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
        }

        // A. Account.
        let userHash: String
        switch await store.availability() {
        case .unavailable:
            return SyncPassResult(outcome: SyncOutcome.unavailable, state: state)
        case .available(let hash):
            if let known = state.userHash, known != hash {
                state.halt = SyncHalt.accountChanged
                return SyncPassResult(outcome: SyncOutcome.halted(SyncHalt.accountChanged), state: state)
            }
            userHash = hash
        }
        if Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
        }

        // B. Fetch the whole zone.
        let documents: [SyncDocument]
        do {
            documents = try await store.fetchAll(createZone: !state.hasSynced)
        } catch {
            return fetchFailed(error, state: state)
        }
        let bindsAccount: Bool = state.userHash != userHash || !state.hasSynced
        state.userHash = userHash
        state.hasSynced = true
        if Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
        }

        // B1. Account-binding checkpoint (M-01): the binding is durable before any data of this account is applied.
        if bindsAccount {
            do {
                try await checkpoint(state)
            } catch {
                let outcome: SyncOutcome = (error is CancellationError || Task.isCancelled)
                    ? SyncOutcome.disabled : SyncOutcome.checkpointFailed
                return SyncPassResult(outcome: outcome, state: state)
            }
            if Task.isCancelled {
                return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
            }
        }

        // B2. The account again, after the download and right before applying it (DATA-12): a sign-out or switch
        // since step A means the fetched documents may belong to an account this device no longer serves.
        switch await store.availability() {
        case .unavailable:
            return SyncPassResult(outcome: SyncOutcome.unavailable, state: state)
        case .available(let hash):
            if hash != userHash {
                state.halt = SyncHalt.accountChanged
                return SyncPassResult(outcome: SyncOutcome.halted(SyncHalt.accountChanged), state: state)
            }
        }
        if Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
        }

        // C. Exchange: the only place local data is read or written.
        let exchanged: SyncExchangeResult
        do {
            exchanged = try await exchange(documents)
        } catch {
            let outcome: SyncOutcome = (error is CancellationError || Task.isCancelled)
                ? SyncOutcome.disabled : SyncOutcome.applyFailed
            return SyncPassResult(outcome: outcome, state: state)
        }
        if Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state, skipped: exchanged.skipped)
        }

        // D. Upload, each document with the tag read in step B.
        var fetchedKeys: Set<String> = []
        var fetchedTags: [String: Data] = [:]
        for document in documents {
            fetchedKeys.insert(document.key)
            fetchedTags[document.key] = document.tag
        }
        var uploaded: [String] = []
        var conflicted: [String] = []
        var attempted: Set<String> = []
        var stopped: SyncPendingReason? = nil
        var retryAfter: Int? = nil
        var cancelled = false
        if uploadsBlockedByQuota {
            if !exchanged.uploads.isEmpty {
                stopped = SyncPendingReason.quotaExceeded
            }
        } else {
            uploads: for upload in exchanged.uploads {
                let document: SyncDocument = upload.document
                let key: String = document.key
                // S1 at the seam: an upload goes out only with the tag of the copy read in step B (nil: there was
                // none), and once per key. Anything else was planned against other data: leave it to the next pass.
                let expected: Data? = fetchedKeys.contains(key) ? fetchedTags[key] : nil
                if document.tag != expected || attempted.contains(key) {
                    conflicted.append(key)
                    continue
                }
                attempted.insert(key)
                if Task.isCancelled {
                    cancelled = true
                    break uploads
                }
                do {
                    switch try await store.save(document) {
                    case .saved:
                        uploaded.append(key)
                    case .conflict:
                        conflicted.append(key)
                    }
                } catch let error as SyncStoreError {
                    switch error {
                    case .quotaExceeded:
                        uploadsBlockedByQuota = true
                        stopped = SyncPendingReason.quotaExceeded
                    case .accountChanged:
                        state.halt = SyncHalt.accountChanged
                    case .zoneMissing:
                        // The zone existed in step B: the user deleted the app's iCloud data. No re-upload.
                        state.halt = SyncHalt.zoneDeleted
                    case .offline(let seconds):
                        stopped = SyncPendingReason.offline
                        retryAfter = SyncEngine.clampedRetryAfter(seconds)
                    case .failed:
                        stopped = SyncPendingReason.offline
                    }
                    break uploads
                } catch {
                    if error is CancellationError || Task.isCancelled {
                        cancelled = true
                    } else {
                        stopped = SyncPendingReason.offline
                    }
                    break uploads
                }
            }
        }

        // E. Outcome.
        let outcome: SyncOutcome
        if let halt = state.halt {
            outcome = SyncOutcome.halted(halt)
        } else if cancelled {
            outcome = SyncOutcome.disabled
        } else if let reason = stopped {
            outcome = SyncOutcome.pending(reason)
        } else if !conflicted.isEmpty {
            outcome = SyncOutcome.pending(SyncPendingReason.conflict)
        } else if exchanged.skipped.values.contains(SyncSkip.invalidLocal) {
            outcome = SyncOutcome.pending(SyncPendingReason.invalidLocalData)
        } else if !exchanged.skipped.isEmpty {
            outcome = SyncOutcome.pending(SyncPendingReason.skippedDocuments)
        } else {
            outcome = SyncOutcome.synced
        }
        return SyncPassResult(outcome: outcome, state: state, uploaded: uploaded, conflicted: conflicted,
                              skipped: exchanged.skipped, retryAfter: retryAfter)
    }

    /// The conflict rule of §3.1: one pass, and when it ends `.pending(.conflict)`, exactly one more whole pass at
    /// once (from the first pass's state, with a fresh exchange). Anything still pending waits for the next trigger.
    /// The result is the second pass's, with the keys uploaded by both passes.
    public func runResolvingConflict(state: SyncState,
                                     checkpoint: @Sendable (SyncState) async throws -> Void,
                                     exchange: @Sendable ([SyncDocument]) async throws -> SyncExchangeResult) async
        -> SyncPassResult {
        let first: SyncPassResult = await run(state: state, checkpoint: checkpoint, exchange: exchange)
        guard first.outcome == SyncOutcome.pending(SyncPendingReason.conflict) else { return first }
        var second: SyncPassResult = await run(state: first.state, checkpoint: checkpoint, exchange: exchange)
        second.uploaded = first.uploaded + second.uploaded
        return second
    }

    // MARK: - Helpers

    /// Step B failed: nothing was read, nothing is written.
    private func fetchFailed(_ error: Error, state current: SyncState) -> SyncPassResult {
        var state: SyncState = current
        if error is CancellationError || Task.isCancelled {
            return SyncPassResult(outcome: SyncOutcome.disabled, state: state)
        }
        guard let known = error as? SyncStoreError else {
            return SyncPassResult(outcome: SyncOutcome.offline, state: state)
        }
        switch known {
        case .accountChanged:
            state.halt = SyncHalt.accountChanged
            return SyncPassResult(outcome: SyncOutcome.halted(SyncHalt.accountChanged), state: state)
        case .zoneMissing:
            // Gone after this device had synced: the user deleted the data. No automatic re-upload. (Before the
            // first sync the store creates the zone; a missing zone there is just a failure.)
            if state.hasSynced {
                state.halt = SyncHalt.zoneDeleted
                return SyncPassResult(outcome: SyncOutcome.halted(SyncHalt.zoneDeleted), state: state)
            }
            return SyncPassResult(outcome: SyncOutcome.offline, state: state)
        case .offline(let seconds):
            return SyncPassResult(outcome: SyncOutcome.offline, state: state,
                                  retryAfter: SyncEngine.clampedRetryAfter(seconds))
        case .quotaExceeded, .failed:
            return SyncPassResult(outcome: SyncOutcome.offline, state: state)
        }
    }

    /// A positive server delay, at most `maxRetryAfter`; nil otherwise.
    private static func clampedRetryAfter(_ seconds: Int?) -> Int? {
        guard let seconds = seconds, seconds > 0 else { return nil }
        return min(seconds, SyncEngine.maxRetryAfter)
    }
}
