import Foundation

// `SyncUpload`'s initializer is fileprivate so that only `SyncPlanner`, in this file, can make an upload
// (invariant S1: every upload is `merge(server copy just read, local)` carrying that copy's tag).

/// One document to write in step D of a pass (Y2 redesign §3.1): `merge(server copy read in step B, local)`,
/// encoded by `SyncDocuments.encode`, carrying the tag of that server copy (nil = there was none: insert-only).
public struct SyncUpload: Hashable, Sendable {
    public let document: SyncDocument

    fileprivate init(document: SyncDocument) {
        self.document = document
    }
}

/// Why a document was skipped whole in a pass: no local write and no upload (§3.3, §3.4).
public enum SyncSkip: String, Hashable, Sendable {
    /// The server copy has a newer `schema`, does not decode strictly, or holds a number outside §6.
    case unreadableServer
    /// The local side was not read completely (`SyncLocalDoc.unreadable`).
    case unreadableLocal
    /// The local value holds a number outside §6, or its payload would exceed the byte cap.
    case invalidLocal
    /// A save slot whose "ended" rule reads a document that was skipped in this pass (§3.4 prerequisite rule).
    case prerequisiteSkipped
}

/// What the app's exchange step (step C) hands back to the engine: the uploads of its plan and the skipped keys.
public struct SyncExchangeResult: Hashable, Sendable {
    public var uploads: [SyncUpload]
    /// By document key.
    public var skipped: [String: SyncSkip]

    public init(uploads: [SyncUpload] = [], skipped: [String: SyncSkip] = [:]) {
        self.uploads = uploads
        self.skipped = skipped
    }
}

/// The outcome of `SyncPlanner.plan` (Y2 redesign §3.6): what step C writes locally and what step D uploads.
///
/// The app applies it in a fixed order (§11 Y3a): (1) copy every slot in `backUpSlots` to `sync-replaced/` (a failed
/// copy aborts the whole apply), (2) remove the files of `retireSlots` and write `writeSaves`, (3) `infinite`,
/// (4) `progress`, (5) `history`.
///
/// Slot lists: `backUpSlots` names every slot whose **existing local file** is replaced or retired by this plan, so
/// it contains every key of `retireSlots` and every key of `writeSaves` that had a local file. `retireSlots` and
/// `writeSaves` are disjoint: a slot whose ended local game is retired and that then receives the server's live save
/// is only in `writeSaves` (and `backUpSlots`). Lists are sorted.
public struct SyncPlan: Hashable, Sendable {
    /// The merged level progress to write locally; nil = unchanged.
    public var progress: LevelProgress?
    /// The merged infinite progress to write locally; nil = unchanged.
    public var infinite: InfiniteProgress?
    /// The merged history to write locally (oldest first, `seq` 1…n); nil = unchanged.
    public var history: [HistoryRecord]?
    /// By slot key: the server's save to write into that slot (never a pinned slot).
    public var writeSaves: [String: SaveGame]
    /// Slots whose existing local file must be copied to `sync-replaced/` before anything else is written.
    public var backUpSlots: [String]
    /// Slots whose local file holds a game that has ended: moved away (after the backup), the slot becomes empty.
    public var retireSlots: [String]
    /// Sorted by key; at most one per key.
    public var uploads: [SyncUpload]
    /// By document key.
    public var skipped: [String: SyncSkip]

    public init(progress: LevelProgress? = nil, infinite: InfiniteProgress? = nil, history: [HistoryRecord]? = nil,
                writeSaves: [String: SaveGame] = [:], backUpSlots: [String] = [], retireSlots: [String] = [],
                uploads: [SyncUpload] = [], skipped: [String: SyncSkip] = [:]) {
        self.progress = progress
        self.infinite = infinite
        self.history = history
        self.writeSaves = writeSaves
        self.backUpSlots = backUpSlots
        self.retireSlots = retireSlots
        self.uploads = uploads
        self.skipped = skipped
    }

    /// True when applying the plan writes, moves or copies at least one local file.
    public var changesLocalData: Bool {
        return progress != nil || infinite != nil || history != nil || !writeSaves.isEmpty || !backUpSlots.isEmpty
            || !retireSlots.isEmpty
    }

    /// What step C returns to the engine.
    public var exchangeResult: SyncExchangeResult {
        return SyncExchangeResult(uploads: uploads, skipped: skipped)
    }
}

/// The pure heart of a pass (Y2 redesign §3.1 step C, §3.3, §3.4): given the local data as it is now and every
/// server document just fetched, decide what to write locally and what to upload. No clock, no stored state: the
/// same inputs always give the same plan.
public enum SyncPlanner {

    /// - Parameters:
    ///   - local: the stores as they are at this moment (`SyncLocal`, §3.6).
    ///   - server: every document of the zone, each with its tag (step B). Unknown keys are ignored.
    ///   - pinnedSlots: the slot of the game on screen, including a game whose generation is in flight. A pinned
    ///     slot is never written, replaced or retired; its live local save may still be uploaded.
    public static func plan(local: SyncLocal, server: [SyncDocument], pinnedSlots: Set<String> = []) -> SyncPlan {
        var plan = SyncPlan()
        var uploads: [String: SyncUpload] = [:]
        let copies: [String: ServerCopy] = serverCopies(server)

        // Level progress, infinite progress, history: joins (§3.3).
        let progress: LevelProgress? = planProgress(local: local.progress, server: copies[SyncDocuments.progressKey],
                                                    plan: &plan, uploads: &uploads)
        let infinite: InfiniteProgress? = planInfinite(local: local.infinite,
                                                       server: copies[SyncDocuments.infiniteKey],
                                                       plan: &plan, uploads: &uploads)
        let history: [HistoryRecord]? = planHistory(local: local.history, server: copies[SyncDocuments.historyKey],
                                                    plan: &plan, uploads: &uploads)

        // Save slots (§3.4), against the merged data of this pass.
        let ended = EndedRule(progress: progress, infinite: infinite, history: history)
        var slots: Set<String> = Set(local.saves.keys)
        for key in copies.keys {
            if case .save(let slot)? = SyncDocuments.kind(of: key) {
                slots.insert(slot)
            }
        }
        var backUp: [String] = []
        var retire: [String] = []
        for slot in slots.sorted() {
            planSlot(slot, local: local.saves[slot], server: copies[SyncDocuments.saveKey(slot: slot)],
                     pinned: pinnedSlots.contains(slot), ended: ended, plan: &plan, uploads: &uploads,
                     backUp: &backUp, retire: &retire)
        }
        plan.backUpSlots = backUp
        plan.retireSlots = retire
        plan.uploads = uploads.keys.sorted().compactMap { uploads[$0] }
        return plan
    }

    // MARK: - Server side

    /// A server document of a known type, as read in step B.
    private enum ServerCopy {
        case value(SyncContent, tag: Data?)
        case unreadable
    }

    /// Every document of a known type, decoded strictly. A key that appears twice is unreadable (which copy's tag
    /// would be the right one is unknown).
    private static func serverCopies(_ documents: [SyncDocument]) -> [String: ServerCopy] {
        var result: [String: ServerCopy] = [:]
        for document in documents {
            guard SyncDocuments.kind(of: document.key) != nil else { continue }
            if result[document.key] != nil {
                result[document.key] = ServerCopy.unreadable
                continue
            }
            if let content = SyncDocuments.decode(document) {
                result[document.key] = ServerCopy.value(content, tag: document.tag)
            } else {
                result[document.key] = ServerCopy.unreadable
            }
        }
        return result
    }

    private static func upload(key: String, payload: Data, tag: Data?, into uploads: inout [String: SyncUpload]) {
        let document = SyncDocument(key: key, payload: payload, schema: SyncDocuments.currentSchema, tag: tag)
        uploads[key] = SyncUpload(document: document)
    }

    // MARK: - Joins (§3.3)

    /// Returns the merged value, or nil when the document was skipped.
    private static func planProgress(local: SyncLocalDoc<LevelProgress>, server: ServerCopy?, plan: inout SyncPlan,
                                     uploads: inout [String: SyncUpload]) -> LevelProgress? {
        let key: String = SyncDocuments.progressKey
        guard let mine = local.readable else {
            plan.skipped[key] = SyncSkip.unreadableLocal
            return nil
        }
        var theirs: LevelProgress? = nil
        var tag: Data? = nil
        switch server {
        case .none:
            break
        case .some(.unreadable):
            plan.skipped[key] = SyncSkip.unreadableServer
            return nil
        case .some(.value(let content, let serverTag)):
            guard case .progress(let value) = content else {
                plan.skipped[key] = SyncSkip.unreadableServer
                return nil
            }
            theirs = value
            tag = serverTag
        }
        guard SyncDocuments.isValid(SyncContent.progress(mine)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        let merged: LevelProgress = theirs.map { SyncMerge.levelProgress(mine, $0) } ?? mine
        guard let payload = SyncDocuments.encode(SyncContent.progress(merged)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        if merged != mine {
            plan.progress = merged
        }
        if let theirs = theirs {
            if SyncDocuments.encode(SyncContent.progress(theirs)) != payload {
                upload(key: key, payload: payload, tag: tag, into: &uploads)
            }
        } else if !merged.records.isEmpty {
            upload(key: key, payload: payload, tag: nil, into: &uploads)
        }
        return merged
    }

    private static func planInfinite(local: SyncLocalDoc<InfiniteProgress>, server: ServerCopy?,
                                     plan: inout SyncPlan, uploads: inout [String: SyncUpload]) -> InfiniteProgress? {
        let key: String = SyncDocuments.infiniteKey
        guard let mine = local.readable else {
            plan.skipped[key] = SyncSkip.unreadableLocal
            return nil
        }
        var theirs: InfiniteProgress? = nil
        var tag: Data? = nil
        switch server {
        case .none:
            break
        case .some(.unreadable):
            plan.skipped[key] = SyncSkip.unreadableServer
            return nil
        case .some(.value(let content, let serverTag)):
            guard case .infinite(let value) = content else {
                plan.skipped[key] = SyncSkip.unreadableServer
                return nil
            }
            theirs = value
            tag = serverTag
        }
        guard SyncDocuments.isValid(SyncContent.infinite(mine)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        let merged: InfiniteProgress = theirs.map { SyncMerge.infinite(mine, $0) } ?? mine
        guard let payload = SyncDocuments.encode(SyncContent.infinite(merged)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        if merged != mine {
            plan.infinite = merged
        }
        if let theirs = theirs {
            if SyncDocuments.encode(SyncContent.infinite(theirs)) != payload {
                upload(key: key, payload: payload, tag: tag, into: &uploads)
            }
        } else if !merged.stats.isEmpty || !merged.cursors.isEmpty {
            upload(key: key, payload: payload, tag: nil, into: &uploads)
        }
        return merged
    }

    /// The merged history is `SyncMerge.history(local, server)` (`seq` 1…n); it is written locally when its canonical
    /// form differs from the local log's, and uploaded (canonical, `seq` 0) when it differs from the server copy.
    private static func planHistory(local: SyncLocalDoc<[HistoryRecord]>, server: ServerCopy?, plan: inout SyncPlan,
                                    uploads: inout [String: SyncUpload]) -> [HistoryRecord]? {
        let key: String = SyncDocuments.historyKey
        guard let mine = local.readable else {
            plan.skipped[key] = SyncSkip.unreadableLocal
            return nil
        }
        var theirs: [HistoryRecord]? = nil
        var tag: Data? = nil
        switch server {
        case .none:
            break
        case .some(.unreadable):
            plan.skipped[key] = SyncSkip.unreadableServer
            return nil
        case .some(.value(let content, let serverTag)):
            guard case .history(let value) = content else {
                plan.skipped[key] = SyncSkip.unreadableServer
                return nil
            }
            theirs = value
            tag = serverTag
        }
        guard SyncDocuments.isValid(SyncContent.history(mine)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        let merged: [HistoryRecord] = SyncMerge.history(mine, theirs ?? [], limit: HistoryLog.maxRecords)
        guard let payload = SyncDocuments.encode(SyncContent.history(merged)) else {
            plan.skipped[key] = SyncSkip.invalidLocal
            return nil
        }
        if SyncDocuments.canonicalHistory(merged) != SyncDocuments.canonicalHistory(mine) {
            plan.history = merged
        }
        if let theirs = theirs {
            if SyncDocuments.encode(SyncContent.history(theirs)) != payload {
                upload(key: key, payload: payload, tag: tag, into: &uploads)
            }
        } else if !merged.isEmpty {
            upload(key: key, payload: payload, tag: nil, into: &uploads)
        }
        return merged
    }

    // MARK: - Save slots (§3.4)

    /// One game instance: request, normalized base seed, start time.
    private struct GameInstance: Hashable {
        let request: GenerationRequest
        let seedHex: String
        let startedAt: Int?
    }

    /// The seed in the 16-digit upper-case form (`SaveGame.hex`), or the text as it is when it does not parse.
    private static func normalizedSeed(_ hex: String) -> String {
        return UInt64(hex, radix: 16).map { SaveGame.hex($0) } ?? hex
    }

    /// "Ended" (§3.4), evaluated against the merged data of this pass. A nil input is a skipped document; the
    /// prerequisite rule keeps every slot that would read it out of the plan.
    private struct EndedRule {
        let progress: LevelProgress
        let infinite: InfiniteProgress
        let completedGames: Set<GameInstance>

        init(progress: LevelProgress?, infinite: InfiniteProgress?, history: [HistoryRecord]?) {
            self.progress = progress ?? LevelProgress()
            self.infinite = infinite ?? InfiniteProgress()
            var games: Set<GameInstance> = []
            for record in history ?? [] where record.outcome == HistoryOutcome.completed {
                games.insert(GameInstance(request: record.request,
                                          seedHex: SyncPlanner.normalizedSeed(record.baseSeedHex),
                                          startedAt: record.startedAt))
            }
            self.completedGames = games
        }

        func isEnded(_ save: SaveGame) -> Bool {
            switch save.request.source {
            case .infinite:
                return infinite.isStale(save.request)
            case .level(let level):
                if let preset = save.request.difficulty.preset {
                    let record: LevelRecord? = progress.record(mode: save.request.mode, preset: preset, level: level)
                    guard record?.completed == true else { return false }
                }
                return hasCompletedRow(save)
            case .random:
                return hasCompletedRow(save)
            }
        }

        private func hasCompletedRow(_ save: SaveGame) -> Bool {
            let seed: String = save.baseSeed.map { SaveGame.hex($0) } ?? save.baseSeedHex
            let game = GameInstance(request: save.request, seedHex: seed, startedAt: save.startedAt)
            return completedGames.contains(game)
        }
    }

    /// The slot table of §3.4.
    private static func planSlot(_ slot: String, local: SyncLocalDoc<SaveGame>?, server: ServerCopy?, pinned: Bool,
                                 ended: EndedRule, plan: inout SyncPlan, uploads: inout [String: SyncUpload],
                                 backUp: inout [String], retire: inout [String]) {
        let key: String = SyncDocuments.saveKey(slot: slot)

        // unreadable | any, any | unreadable → skip.
        if case .unreadable? = local {
            plan.skipped[key] = SyncSkip.unreadableLocal
            return
        }
        var theirs: SyncedSave? = nil
        var tag: Data? = nil
        switch server {
        case .none:
            break
        case .some(.unreadable):
            plan.skipped[key] = SyncSkip.unreadableServer
            return
        case .some(.value(let content, let serverTag)):
            guard case .save(_, let entry) = content else {
                plan.skipped[key] = SyncSkip.unreadableServer
                return
            }
            theirs = entry
            tag = serverTag
        }

        // Prerequisite rule: "ended" is only as good as the merged data behind it.
        // Level slots (`main`, minefield's `mine`) depend on progress and history; infinite slots on infinite.
        let prerequisites: [String] = SaveSlot.isLevelSlot(slot)
            ? [SyncDocuments.progressKey, SyncDocuments.historyKey]
            : [SyncDocuments.infiniteKey]
        if prerequisites.contains(where: { plan.skipped[$0] != nil }) {
            plan.skipped[key] = SyncSkip.prerequisiteSkipped
            return
        }

        // A local save outside a supported slot, or in a slot its request does not map to, is never synced.
        var mine: SaveGame? = local?.readable
        if let save = mine {
            guard SyncDocuments.isSupportedSlot(slot), SaveSlot.key(for: save.request) == slot else {
                plan.skipped[key] = SyncSkip.invalidLocal
                return
            }
        }

        // An ended local game: left alone entirely when pinned; otherwise retired, and the slot counts as "none".
        var hadLocalFile = false
        var retired = false
        if let save = mine {
            hadLocalFile = true
            if ended.isEnded(save) {
                if pinned { return }
                retired = true
                mine = nil
            }
        }

        var theirsLive: SaveGame? = nil
        var theirsEnded = false
        if let save = theirs?.save {
            if ended.isEnded(save) {
                theirsEnded = true
            } else {
                theirsLive = save
            }
        }

        if let save = mine {
            // live | …
            let wire = SyncedSave(syncing: save, fallbackUpdatedAt: save.updatedAt ?? 0)
            guard let payload = SyncDocuments.encode(SyncContent.save(slot: slot, wire)) else {
                plan.skipped[key] = SyncSkip.invalidLocal
                return
            }
            guard let theirs = theirs, theirsLive != nil else {
                // live | absent / empty / ended → upload wire(L) with R's tag.
                upload(key: key, payload: payload, tag: tag, into: &uploads)
                return
            }
            if SyncDocuments.encode(SyncContent.save(slot: slot, theirs)) == payload {
                return  // live | live, wire(L) = R: the local file keeps its full undo stack.
            }
            if SyncMerge.saveSlot(wire, theirs) == wire {
                upload(key: key, payload: payload, tag: tag, into: &uploads)
                return
            }
            // `saveSlot` picks R: replace the local file (after a backup), unless pinned.
            if pinned { return }
            if let replacement = theirs.save {
                plan.writeSaves[slot] = replacement
                backUp.append(slot)
            }
            return
        }

        // none | …  (a retired local file is moved away whatever happens below)
        if pinned { return }
        if let live = theirsLive {
            // none | live → write R's save.
            plan.writeSaves[slot] = live
            if hadLocalFile { backUp.append(slot) }
            return
        }
        if retired {
            backUp.append(slot)
            retire.append(slot)
        }
        if theirsEnded, let theirs = theirs {
            // none | ended → upload `empty` with R's stamp and tag (two devices write identical bytes).
            let empty = SyncedSave.tombstone(at: theirs.updatedAt)
            if let payload = SyncDocuments.encode(SyncContent.save(slot: slot, empty)) {
                upload(key: key, payload: payload, tag: tag, into: &uploads)
            }
        }
        // none | absent / empty → nothing.
    }
}
