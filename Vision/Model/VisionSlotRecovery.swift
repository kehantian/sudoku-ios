import Foundation
import SudokuCore

// Slice S1a (plan learn-infinite v2, §3.1.3-§3.1.4): the five live save names (`current.json` and the four classic
// preset Infinite slots), `progress.json` and the two outcome files are checked before the shared `AppModel` opens a
// store; user-save bytes are only ever moved by an exclusive rename or copied by a create-only publication, never
// deleted or replaced; every write of an attached game is checked against the bytes the session owns; an Infinite
// predecessor is kept in a hold until both outcomes are on disk; one outcome gate per prepared store stops every
// recorded outcome after an unverified one. Nothing here edits shared code.

// MARK: - Bounds and names

/// Numeric admission bounds (§3.1.3 (3)).
enum VisionBounds {
    /// Cursors, Infinite indices, history sequences, elapsed seconds, hints, mistakes and every stat but the total.
    static let counterCap: Int = 1_000_000_000
    /// `InfiniteStats.totalSeconds`.
    static let totalSecondsCap: Int = 1_000_000_000_000
}

/// File names and name patterns of the prepared store.
enum VisionSlotNames {
    static let progressFile: String = "progress.json"
    static let infiniteFile: String = "infinite.json"
    static let historyFile: String = "history.json"
    static let unreadableSuffix: String = StoreMigration.unreadableSuffix
    /// `parked-slot-<unique>-<live name>`: an unsafe or ineligible live entry, moved aside (same prefix as the
    /// existing excluded-slot parking, `VisionStorage.parkedSlotPrefix`).
    static let parkedPrefix: String = "parked-slot-"
    /// `original-slot-<unique>-<live name>`: an immutable copy of an eligible live save, or the latest Classic save
    /// moved out of the live name after its completion was verified.
    static let originalPrefix: String = "original-slot-"
    /// `held-slot-<uuid>-<completed|skipped>-<live name>`: an Infinite predecessor held through its outcome.
    static let heldPrefix: String = "held-slot-"
    /// `restoring-<uuid>.json`: a staging file of the create-only publication.
    static let stagingPrefix: String = "restoring-"
    static let txSuffix: String = ".tx"
    static let resolvedSuffix: String = ".resolved"

    /// The classic preset Infinite request of `preset` at `index`.
    static func presetRequest(_ preset: Preset, index: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(preset),
                                 source: SeedSource.infinite(index))
    }

    /// The slot file of the classic preset stream `preset` (`save-inf-classic-<preset>.json`).
    static func presetFileName(_ preset: Preset) -> String {
        return SaveSlot.fileName(SaveSlot.key(for: presetRequest(preset, index: 1)))
    }

    static func streamKey(_ preset: Preset) -> String {
        return InfiniteProgress.streamKey(mode: GameMode.classic, difficulty: Difficulty.preset(preset))
    }

    static func bucketKey(_ preset: Preset) -> String {
        return InfiniteProgress.bucketKey(mode: GameMode.classic, difficulty: Difficulty.preset(preset))
    }

    /// The four classic preset slot files, in preset order.
    static var presetFileNames: [String] {
        return Preset.allCases.map { (preset: Preset) -> String in presetFileName(preset) }
    }

    /// The five live names: the level slot and the four preset slots.
    static var liveNames: [String] {
        return [SaveSlot.mainFileName] + presetFileNames
    }

    /// The preset whose slot file is `name`, nil for any other name.
    static func preset(ofFileName name: String) -> Preset? {
        for preset in Preset.allCases where presetFileName(preset) == name {
            return preset
        }
        return nil
    }

    /// `<unix seconds>-<8 hex digits>`: unique per call.
    static func unique(_ now: Date) -> String {
        let random: String = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        return String(Int(now.timeIntervalSince1970)) + "-" + random.lowercased()
    }

    /// `name` is a copy of live name `live` kept under one of the scan-ignored prefixes (not a sidecar).
    static func isCopy(_ name: String, of live: String) -> Bool {
        guard name.hasSuffix("-" + live) else { return false }
        return name.hasPrefix(parkedPrefix) || name.hasPrefix(originalPrefix) || name.hasPrefix(heldPrefix)
    }
}

// MARK: - Directory entries and the two file primitives

/// A directory entry, probed without following a symbolic link.
enum VisionEntry: Equatable {
    /// Confirmed absence (`ENOENT`): the only state that counts as vacant.
    case absent
    /// A readable regular file and its bytes.
    case file(Data)
    /// Anything else: a symbolic link, a directory, an unreadable entry, an error other than absence.
    case unsafe
}

enum VisionFileError: Error {
    case exclusiveRename(Int32)
}

/// The file operations of the prepared store. Tests replace them to inject failures and races; production uses
/// `standard`.
struct VisionFileOps {
    var probe: (URL) -> VisionEntry
    /// Creates a new file with `data`; fails if the name exists.
    var writeNew: (Data, URL) throws -> Void
    /// Renames `source` to `target`; fails if `target` exists (never replaces).
    var renameExclusive: (URL, URL) throws -> Void
    /// Removes one of this operation's own staging files.
    var removeStaging: (URL) -> Void

    static var standard: VisionFileOps {
        return VisionFileOps(probe: VisionFileOps.probeEntry, writeNew: VisionFileOps.writeNewFile,
                             renameExclusive: VisionFileOps.renameExclusiveItem,
                             removeStaging: VisionFileOps.removeItem)
    }

    /// `RENAME_EXCL` of `renamex_np(2)`.
    static let renameExclusiveFlag: UInt32 = 0x0000_0004

    static func probeEntry(_ url: URL) -> VisionEntry {
        let path: String = url.path
        var info = stat()
        if lstat(path, &info) != 0 {
            return errno == ENOENT ? VisionEntry.absent : VisionEntry.unsafe
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let type = attributes[FileAttributeKey.type] as? FileAttributeType,
              type == FileAttributeType.typeRegular else {
            return VisionEntry.unsafe
        }
        guard let data = try? Data(contentsOf: url) else { return VisionEntry.unsafe }
        return VisionEntry.file(data)
    }

    static func writeNewFile(_ data: Data, _ url: URL) throws {
        try data.write(to: url, options: [Data.WritingOptions.withoutOverwriting])
    }

    static func renameExclusiveItem(_ source: URL, _ target: URL) throws {
        let status: Int32 = renamex_np(source.path, target.path, VisionFileOps.renameExclusiveFlag)
        if status != 0 {
            throw VisionFileError.exclusiveRename(errno)
        }
    }

    static func removeItem(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}

/// The create-only publication primitive (§3.1.3 (6)) and the preservation helper (§3.1.3 (1)).
enum VisionPublish {
    /// Stages `data` at a unique same-directory `restoring-<uuid>.json`, then publishes it as `name` by exclusive
    /// rename and reads it back. False on any failure: an existing `name` is never replaced, and only this call's
    /// own staging file is removed.
    static func exclusive(_ data: Data, as name: String, in directory: URL, ops: VisionFileOps) -> Bool {
        let staging: URL = directory.appendingPathComponent(VisionSlotNames.stagingPrefix + UUID().uuidString + ".json",
                                                            isDirectory: false)
        let target: URL = directory.appendingPathComponent(name, isDirectory: false)
        do {
            try ops.writeNew(data, staging)
        } catch {
            if ops.probe(staging) != VisionEntry.absent {
                ops.removeStaging(staging)
            }
            return false
        }
        guard ops.probe(staging) == VisionEntry.file(data) else {
            ops.removeStaging(staging)
            return false
        }
        do {
            try ops.renameExclusive(staging, target)
        } catch {
            ops.removeStaging(staging)
            return false
        }
        return ops.probe(target) == VisionEntry.file(data)
    }

    /// Moves entry `name` to the new unique name `prefix<unique>-<name>` by exclusive rename and checks that the
    /// moved entry is the one that was probed (`expected`: the bytes, or nil for an entry that is not a readable
    /// regular file) and that `name` is vacant. The new name, nil on failure (the entry is then left as it is).
    static func move(_ name: String, prefix: String, expected: Data?, in directory: URL, now: Date,
                     ops: VisionFileOps) -> String? {
        let source: URL = directory.appendingPathComponent(name, isDirectory: false)
        let newName: String = prefix + VisionSlotNames.unique(now) + "-" + name
        let target: URL = directory.appendingPathComponent(newName, isDirectory: false)
        do {
            try ops.renameExclusive(source, target)
        } catch {
            NSLog("VisionSlotRecovery: could not move %@ aside", name)
            return nil
        }
        if let bytes = expected, ops.probe(target) != VisionEntry.file(bytes) {
            return nil
        }
        guard ops.probe(source) == VisionEntry.absent else { return nil }
        return newName
    }

    /// The preservation helper for an eligible live save: an already present parked, held or archived copy of
    /// `live` with exactly `data` is reused; otherwise `original-slot-<unique>-<live>` is published create-only and
    /// read back. The copy's name, nil on failure.
    static func preserve(_ data: Data, live: String, in directory: URL, now: Date, ops: VisionFileOps) -> String? {
        for name in VisionSlotRules.directoryNames(directory) where VisionSlotNames.isCopy(name, of: live) {
            if ops.probe(directory.appendingPathComponent(name, isDirectory: false)) == VisionEntry.file(data) {
                return name
            }
        }
        let archive: String = VisionSlotNames.originalPrefix + VisionSlotNames.unique(now) + "-" + live
        return exclusive(data, as: archive, in: directory, ops: ops) ? archive : nil
    }
}

// MARK: - Validation

/// A file as read for admission.
enum VisionRead<Value> {
    /// The file and its `.unreadable` companion are both confirmed absent.
    case absent
    case valid(Value, Data)
    /// Anything that may not be opened by the shared stores.
    case unsafe
}

/// The last verified disk state of `progress.json`.
enum VisionProgressDisk: Equatable {
    case absent
    case verified(Data, LevelProgress)
}

/// What one classic preset stream's evidence says (§3.1.3 (4)).
struct VisionStreamFacts: Equatable {
    /// The validated cursor, nil when the stream key is absent from `cursors` (or `infinite.json` is absent).
    var cursor: Int? = nil
    /// Indices of `completed` / `skipped` history records of the stream.
    var endedIndices: [Int] = []
    /// The stream's own stats bucket holds a non-zero field.
    var bucketNonZero: Bool = false
    /// Indices of validated retired holds of the stream.
    var retiredHoldIndices: [Int] = []
    /// Indices of decodable saves of the stream in its live, parked, held and original files (any range).
    var fileIndices: [Int] = []
    /// An unrecognized hold, sidecar or pending hold: the stream is unavailable.
    var unresolved: Bool = false

    /// The stream may not be resumed, restored or generated.
    var isBlocked: Bool {
        let cap: Int = VisionBounds.counterCap
        if unresolved { return true }
        if fileIndices.contains(where: { (n: Int) -> Bool in n > cap }) { return true }
        if endedIndices.contains(where: { (n: Int) -> Bool in n > cap }) { return true }
        if let c = cursor {
            if c > cap { return true }
            if endedIndices.contains(where: { (n: Int) -> Bool in n >= c }) { return true }
            if retiredHoldIndices.contains(where: { (n: Int) -> Bool in n >= c }) { return true }
            return false
        }
        if !endedIndices.isEmpty || !retiredHoldIndices.isEmpty || bucketNonZero { return true }
        return fileIndices.contains(where: { (n: Int) -> Bool in n > 1 })
    }

    /// The index a new puzzle of the stream gets.
    var generationIndex: Int {
        return cursor ?? 1
    }
}

/// The strict shape of `infinite.json` (§3.1.3 (3)): required schema, cursors and stats; every bucket field an
/// integer when present.
private struct VisionStrictInfinite: Decodable {
    struct Bucket: Decodable {
        let completed: Int?
        let currentStreak: Int?
        let bestStreak: Int?
        let bestSeconds: Int?
        let totalSeconds: Int?
    }

    let schemaVersion: Int
    let cursors: [String: Int]
    let stats: [String: Bucket]
}

/// The strict shape of `history.json`: required schema and records array.
private struct VisionStrictHistory: Decodable {
    struct Element: Decodable {}

    let schemaVersion: Int
    let records: [Element]
}

/// A hold's transaction evidence (`<hold>.tx`, §3.1.4).
struct VisionHoldTx: Codable, Equatable {
    var txID: String
    var streamKey: String
    var slotFileName: String
    var request: GenerationRequest
    var outcome: HistoryOutcome
    var baseSeedHex: String
    var startedAt: Int?
    var endedAt: Int
    var seconds: Int
    var mistakes: Int
    var hints: Int
    var assisted: Bool
    var errorHints: Bool
    var preCursor: Int
    var preStats: InfiniteStats
}

/// A hold's resolution (`<hold>.resolved`): `retired` or `resumed`.
struct VisionHoldResolution: Codable, Equatable {
    static let retired: String = "retired"
    static let resumed: String = "resumed"

    var status: String
}

/// A parsed hold name: `held-slot-<uuid>-<completed|skipped>-<live name>`.
struct VisionHoldName: Equatable {
    let name: String
    let outcome: HistoryOutcome
    let live: String

    static func parse(_ name: String) -> VisionHoldName? {
        guard name.hasPrefix(VisionSlotNames.heldPrefix), name.hasSuffix(".json") else { return nil }
        for outcome in [HistoryOutcome.completed, HistoryOutcome.skipped] {
            let marker: String = "-" + outcome.rawValue + "-"
            if let range = name.range(of: marker) {
                let live: String = String(name[range.upperBound...])
                if VisionSlotNames.preset(ofFileName: live) != nil {
                    return VisionHoldName(name: name, outcome: outcome, live: live)
                }
            }
        }
        return nil
    }

    static func make(outcome: HistoryOutcome, live: String) -> String {
        return VisionSlotNames.heldPrefix + UUID().uuidString.lowercased() + "-" + outcome.rawValue + "-" + live
    }
}

/// The pure rules: file validation, save eligibility and stream evidence.
enum VisionSlotRules {
    static func directoryNames(_ directory: URL) -> [String] {
        let names: [String]? = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        return (names ?? []).sorted()
    }

    static func url(_ name: String, in directory: URL) -> URL {
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    /// The Infinite index of `request`, nil for a level or random request.
    static func infiniteIndex(_ request: GenerationRequest) -> Int? {
        if case .infinite(let n) = request.source {
            return n
        }
        return nil
    }

    /// The preset of a classic preset Infinite request, nil for every other request.
    static func preset(ofStream request: GenerationRequest) -> Preset? {
        guard request.mode == GameMode.classic, infiniteIndex(request) != nil else { return nil }
        return request.difficulty.preset
    }

    /// A decodable save's numbers are within the admission caps.
    static func isInRange(_ save: SaveGame) -> Bool {
        let cap: Int = VisionBounds.counterCap
        guard save.elapsedSeconds >= 0, save.elapsedSeconds <= cap else { return false }
        guard save.state.hintsUsed <= cap, save.state.mistakes <= cap else { return false }
        if let n = infiniteIndex(save.request), n > cap {
            return false
        }
        return true
    }

    /// `SaveCodec.decode` plus the caps.
    static func checkedSave(_ data: Data) -> SaveGame? {
        guard let save = SaveCodec.decode(data), isInRange(save) else { return nil }
        return save
    }

    /// An unfinished classic level in its own slot (the level slot).
    static func isEligibleLevel(_ save: SaveGame) -> Bool {
        guard save.request.mode == GameMode.classic, save.request.difficulty.preset != nil else { return false }
        guard case .level = save.request.source else { return false }
        guard SaveSlot.key(for: save.request) == SaveSlot.main else { return false }
        return !save.state.isComplete
    }

    /// An eligible save of the stream of `preset` in slot file `live` (§3.1.3 (4)).
    static func isEligibleStreamSave(_ save: SaveGame, preset: Preset, live: String, facts: VisionStreamFacts,
                                     history: HistoryLog) -> Bool {
        guard isInRange(save), self.preset(ofStream: save.request) == preset,
              SaveSlot.fileName(SaveSlot.key(for: save.request)) == live,
              let n = infiniteIndex(save.request), !save.state.isComplete, !facts.isBlocked else { return false }
        if facts.cursor == nil && n != 1 {
            return false
        }
        guard n >= facts.generationIndex else { return false }
        return !history.containsEnded(save.request)
    }

    // MARK: Level progress

    static func validLevelProgress(_ data: Data) -> LevelProgress? {
        guard let progress = LevelProgress.decode(data) else { return nil }
        let cap: Int = VisionBounds.counterCap
        for (_, record) in progress.records {
            if record.bestSeconds < 0 || record.bestSeconds > cap || record.hints < 0 || record.hints > cap {
                return nil
            }
        }
        return progress
    }

    /// `progress.json` and `progress.json.unreadable` (§3.1.3 (3)).
    static func readProgress(_ directory: URL, ops: VisionFileOps) -> VisionRead<LevelProgress> {
        let name: String = VisionSlotNames.progressFile
        switch ops.probe(url(name, in: directory)) {
        case .file(let data):
            guard let progress = validLevelProgress(data) else { return VisionRead.unsafe }
            return VisionRead.valid(progress, data)
        case .absent:
            let companion: VisionEntry = ops.probe(url(name + VisionSlotNames.unreadableSuffix, in: directory))
            return companion == VisionEntry.absent ? VisionRead.absent : VisionRead.unsafe
        case .unsafe:
            return VisionRead.unsafe
        }
    }

    // MARK: Infinite progress

    static func validInfinite(_ data: Data) -> InfiniteProgress? {
        guard let strict = try? JSONDecoder().decode(VisionStrictInfinite.self, from: data) else { return nil }
        guard strict.schemaVersion >= 1, strict.schemaVersion <= InfiniteProgress.currentVersion else { return nil }
        let cap: Int = VisionBounds.counterCap
        for (_, cursor) in strict.cursors {
            if cursor < 1 || cursor > cap { return nil }
        }
        for (_, bucket) in strict.stats {
            let counters: [Int?] = [bucket.completed, bucket.currentStreak, bucket.bestStreak, bucket.bestSeconds]
            for value in counters {
                if let v = value, v < 0 || v > cap { return nil }
            }
            if let total = bucket.totalSeconds, total < 0 || total > VisionBounds.totalSecondsCap { return nil }
        }
        guard let progress = InfiniteProgress.decode(data) else { return nil }
        guard progress.cursors.count == strict.cursors.count, progress.stats.count == strict.stats.count else {
            return nil
        }
        return progress
    }

    static func readInfinite(_ directory: URL, ops: VisionFileOps) -> VisionRead<InfiniteProgress> {
        let name: String = VisionSlotNames.infiniteFile
        switch ops.probe(url(name, in: directory)) {
        case .file(let data):
            guard let progress = validInfinite(data) else { return VisionRead.unsafe }
            return VisionRead.valid(progress, data)
        case .absent:
            let companion: VisionEntry = ops.probe(url(name + VisionSlotNames.unreadableSuffix, in: directory))
            return companion == VisionEntry.absent ? VisionRead.absent : VisionRead.unsafe
        case .unsafe:
            return VisionRead.unsafe
        }
    }

    // MARK: History

    static func validHistory(_ data: Data) -> HistoryLog? {
        guard let strict = try? JSONDecoder().decode(VisionStrictHistory.self, from: data) else { return nil }
        guard strict.schemaVersion >= 1, strict.schemaVersion <= HistoryLog.currentVersion else { return nil }
        guard let log = HistoryLog.decode(data), log.droppedOnDecode == 0,
              log.records.count == strict.records.count else { return nil }
        let cap: Int = VisionBounds.counterCap
        for record in log.records {
            if record.seq < 0 || record.seq > cap { return nil }
            if let n = infiniteIndex(record.request), n < 1 || n > cap { return nil }
        }
        return log
    }

    static func readHistory(_ directory: URL, ops: VisionFileOps) -> VisionRead<HistoryLog> {
        let name: String = VisionSlotNames.historyFile
        switch ops.probe(url(name, in: directory)) {
        case .file(let data):
            guard let log = validHistory(data) else { return VisionRead.unsafe }
            return VisionRead.valid(log, data)
        case .absent:
            let companion: VisionEntry = ops.probe(url(name + VisionSlotNames.unreadableSuffix, in: directory))
            return companion == VisionEntry.absent ? VisionRead.absent : VisionRead.unsafe
        case .unsafe:
            return VisionRead.unsafe
        }
    }

    /// Both outcome files, validated: nil when either is unsafe. Absent files are the shared empty defaults; the
    /// returned flag says whether `infinite.json` exists.
    static func readOutcomes(_ directory: URL, ops: VisionFileOps)
        -> (infinite: InfiniteProgress, infiniteExists: Bool, history: HistoryLog)? {
        var infinite: InfiniteProgress = InfiniteProgress()
        var exists: Bool = false
        switch readInfinite(directory, ops: ops) {
        case .absent:
            break
        case .valid(let progress, _):
            infinite = progress
            exists = true
        case .unsafe:
            return nil
        }
        var history: HistoryLog = HistoryLog()
        switch readHistory(directory, ops: ops) {
        case .absent:
            break
        case .valid(let log, _):
            history = log
        case .unsafe:
            return nil
        }
        return (infinite: infinite, infiniteExists: exists, history: history)
    }

    static func highestSeq(_ log: HistoryLog) -> Int {
        var highest: Int = 0
        for record in log.records where record.seq > highest {
            highest = record.seq
        }
        return highest
    }

    // MARK: Holds

    /// The status of hold `hold`: its `.resolved` sidecar decoded (nil = pending), or `.unsafe` for a sidecar that
    /// is present but not recognized.
    static func resolution(of hold: String, in directory: URL, ops: VisionFileOps) -> VisionRead<String> {
        switch ops.probe(url(hold + VisionSlotNames.resolvedSuffix, in: directory)) {
        case .absent:
            return VisionRead.absent
        case .file(let data):
            guard let decoded = try? JSONDecoder().decode(VisionHoldResolution.self, from: data),
                  decoded.status == VisionHoldResolution.retired || decoded.status == VisionHoldResolution.resumed else {
                return VisionRead.unsafe
            }
            return VisionRead.valid(decoded.status, data)
        case .unsafe:
            return VisionRead.unsafe
        }
    }

    /// The `.tx` sidecar of `hold`, validated against the hold's name.
    static func transaction(of hold: VisionHoldName, in directory: URL, ops: VisionFileOps) -> VisionRead<VisionHoldTx> {
        switch ops.probe(url(hold.name + VisionSlotNames.txSuffix, in: directory)) {
        case .absent:
            return VisionRead.absent
        case .file(let data):
            guard let tx = try? JSONDecoder().decode(VisionHoldTx.self, from: data), tx.outcome == hold.outcome,
                  tx.slotFileName == hold.live, let preset = preset(ofStream: tx.request),
                  VisionSlotNames.presetFileName(preset) == hold.live,
                  tx.streamKey == VisionSlotNames.streamKey(preset), tx.seconds >= 0,
                  tx.seconds <= VisionBounds.counterCap, tx.mistakes >= 0, tx.hints >= 0 else {
                return VisionRead.unsafe
            }
            return VisionRead.valid(tx, data)
        case .unsafe:
            return VisionRead.unsafe
        }
    }

    // MARK: Stream evidence

    /// The evidence of the stream of `preset` in `directory` (live, parked, held and original files, retired and
    /// pending holds) against the validated outcome files.
    static func streamFacts(_ preset: Preset, directory: URL, infinite: InfiniteProgress, infiniteExists: Bool,
                            history: HistoryLog, ops: VisionFileOps) -> VisionStreamFacts {
        var facts: VisionStreamFacts = VisionStreamFacts()
        if infiniteExists {
            facts.cursor = infinite.cursors[VisionSlotNames.streamKey(preset)]
        }
        for record in history.records {
            guard record.outcome == HistoryOutcome.completed || record.outcome == HistoryOutcome.skipped else {
                continue
            }
            if self.preset(ofStream: record.request) == preset, let n = infiniteIndex(record.request) {
                facts.endedIndices.append(n)
            }
        }
        if let bucket = infinite.stats[VisionSlotNames.bucketKey(preset)] {
            facts.bucketNonZero = bucket != InfiniteStats()
        }
        let live: String = VisionSlotNames.presetFileName(preset)
        for name in directoryNames(directory) where name == live || VisionSlotNames.isCopy(name, of: live) {
            guard case .file(let data) = ops.probe(url(name, in: directory)) else { continue }
            guard let save = SaveCodec.decode(data), self.preset(ofStream: save.request) == preset,
                  let n = infiniteIndex(save.request) else { continue }
            facts.fileIndices.append(n)
            if let hold = VisionHoldName.parse(name) {
                switch resolution(of: hold.name, in: directory, ops: ops) {
                case .valid(let status, _):
                    if status == VisionHoldResolution.retired {
                        facts.retiredHoldIndices.append(n)
                    }
                case .absent, .unsafe:
                    facts.unresolved = true
                }
            }
        }
        for name in directoryNames(directory) where name.hasPrefix(VisionSlotNames.heldPrefix) {
            // A hold whose bytes are not a save of the stream, or a hold of this slot that is not a valid name.
            if name.hasSuffix(VisionSlotNames.txSuffix) || name.hasSuffix(VisionSlotNames.resolvedSuffix) { continue }
            if name.hasSuffix("-" + live) {
                guard VisionHoldName.parse(name) != nil,
                      case .file(let data) = ops.probe(url(name, in: directory)),
                      let save = SaveCodec.decode(data), self.preset(ofStream: save.request) == preset else {
                    facts.unresolved = true
                    continue
                }
            }
        }
        return facts
    }
}

// MARK: - Launch reconciliation of holds

/// What launch reconciliation did (§3.1.4 "Reconcile on launch").
struct VisionReconciliation: Equatable {
    /// Holds resolved by this launch (`retired` or `resumed`).
    var resolved: [String] = []
    /// Holds still pending (their streams and the outcome gate stay blocked).
    var pending: [String] = []
    /// Live names a resumed hold was copied back into.
    var resumed: [String] = []
    /// Outcome files written by a one-sided retry (each at most once per hold).
    var retried: [String] = []
}

enum VisionHoldReconciler {
    /// Reconciles every pending hold of the four preset slots, before the shared model exists. With `writes` false
    /// (incomplete migration) nothing is written and every pending hold stays pending.
    static func reconcile(_ store: FileStore, writes: Bool, ops: VisionFileOps) -> VisionReconciliation {
        let directory: URL = store.directory
        var result: VisionReconciliation = VisionReconciliation()
        var pendingBySlot: [String: [VisionHoldName]] = [:]
        for name in VisionSlotRules.directoryNames(directory) where name.hasPrefix(VisionSlotNames.heldPrefix) {
            if name.hasSuffix(VisionSlotNames.txSuffix) || name.hasSuffix(VisionSlotNames.resolvedSuffix) { continue }
            guard let hold = VisionHoldName.parse(name) else { continue }
            switch VisionSlotRules.resolution(of: name, in: directory, ops: ops) {
            case .absent:
                pendingBySlot[hold.live, default: []].append(hold)
            case .valid:
                break
            case .unsafe:
                result.pending.append(name)
            }
        }
        for live in pendingBySlot.keys.sorted() {
            let holds: [VisionHoldName] = pendingBySlot[live] ?? []
            if holds.count != 1 || !writes {
                result.pending.append(contentsOf: holds.map { (hold: VisionHoldName) -> String in hold.name })
                continue
            }
            let hold: VisionHoldName = holds[0]
            let outcome: Step = reconcileOne(hold, store: store, ops: ops)
            switch outcome {
            case .retired(let retried):
                result.resolved.append(hold.name)
                result.retried.append(contentsOf: retried)
            case .resumed:
                result.resolved.append(hold.name)
                result.resumed.append(hold.live)
            case .pending:
                result.pending.append(hold.name)
            }
        }
        return result
    }

    private enum Step {
        case retired([String])
        case resumed
        case pending
    }

    private static func reconcileOne(_ hold: VisionHoldName, store: FileStore, ops: VisionFileOps) -> Step {
        let directory: URL = store.directory
        guard case .file(let heldData) = ops.probe(VisionSlotRules.url(hold.name, in: directory)),
              let held = SaveCodec.decode(heldData), let preset = VisionSlotRules.preset(ofStream: held.request),
              VisionSlotNames.presetFileName(preset) == hold.live,
              let n = VisionSlotRules.infiniteIndex(held.request) else { return Step.pending }
        var tx: VisionHoldTx? = nil
        switch VisionSlotRules.transaction(of: hold, in: directory, ops: ops) {
        case .absent:
            break
        case .valid(let value, _):
            guard value.request == held.request else { return Step.pending }
            tx = value
        case .unsafe:
            return Step.pending
        }
        guard let outcomes = VisionSlotRules.readOutcomes(directory, ops: ops) else { return Step.pending }
        let request: GenerationRequest = held.request
        let other: HistoryOutcome = hold.outcome == HistoryOutcome.completed ? HistoryOutcome.skipped
            : HistoryOutcome.completed
        let historyDone: Bool = outcomes.history.containsEnded(request, outcome: hold.outcome)
        let conflicting: Bool = outcomes.history.containsEnded(request, outcome: other)
        if conflicting { return Step.pending }
        let streamKey: String = VisionSlotNames.streamKey(preset)
        let cursorValue: Int? = outcomes.infiniteExists ? outcomes.infinite.cursors[streamKey] : nil
        let advanced: Bool = (cursorValue ?? 1) > n
        let liveEntry: VisionEntry = ops.probe(VisionSlotRules.url(hold.live, in: directory))
        let bucket: InfiniteStats = outcomes.infinite.stats[VisionSlotNames.bucketKey(preset)] ?? InfiniteStats()

        // 1. Both outcomes on disk and the live name vacant.
        if historyDone && advanced {
            guard liveEntry == VisionEntry.absent else { return Step.pending }
            return resolve(hold, status: VisionHoldResolution.retired, directory: directory, ops: ops)
                ? Step.retired([]) : Step.pending
        }
        // 2. Neither outcome advanced: the predecessor goes back into its live name.
        if !historyDone && !advanced {
            if let t = tx, bucket != t.preStats { return Step.pending }
            var facts: VisionStreamFacts = VisionSlotRules.streamFacts(preset, directory: directory,
                                                                         infinite: outcomes.infinite,
                                                                         infiniteExists: outcomes.infiniteExists,
                                                                         history: outcomes.history, ops: ops)
            // This hold is what is being reconciled.
            facts.unresolved = false
            guard VisionSlotRules.isInRange(held), !held.state.isComplete, n >= facts.generationIndex,
                  !(facts.cursor == nil && n != 1) else { return Step.pending }
            switch liveEntry {
            case .absent:
                guard VisionPublish.exclusive(heldData, as: hold.live, in: directory, ops: ops) else {
                    return Step.pending
                }
            case .file(let data):
                // Interrupted between publication and the sidecar: accept the identical copy.
                guard data == heldData else { return Step.pending }
            case .unsafe:
                return Step.pending
            }
            return resolve(hold, status: VisionHoldResolution.resumed, directory: directory, ops: ops)
                ? Step.resumed : Step.pending
        }
        guard let t = tx, liveEntry == VisionEntry.absent else { return Step.pending }
        // 3. History committed, `infinite.json` missing.
        if historyDone && !advanced {
            guard bucket == t.preStats else { return Step.pending }
            guard let record = outcomes.history.records.last(where: { (r: HistoryRecord) -> Bool in
                r.request == request && r.outcome == hold.outcome
            }) else { return Step.pending }
            guard record.baseSeedHex == t.baseSeedHex, record.assisted == t.assisted, record.hints == t.hints,
                  record.mistakes == t.mistakes, record.seconds >= t.seconds, record.seconds <= t.seconds + 5,
                  record.seconds <= VisionBounds.counterCap else { return Step.pending }
            var updated: InfiniteProgress = outcomes.infinite
            if hold.outcome == HistoryOutcome.completed {
                guard headroom(bucket, seconds: record.seconds, assisted: record.assisted) else { return Step.pending }
                updated.recordCompleted(mode: GameMode.classic, difficulty: Difficulty.preset(preset), index: n,
                                        seconds: record.seconds, assisted: record.assisted)
            } else {
                updated.recordSkipped(mode: GameMode.classic, difficulty: Difficulty.preset(preset), index: n)
            }
            guard let encoded = updated.encoded(), store.write(encoded, to: VisionSlotNames.infiniteFile) else {
                return Step.pending
            }
            guard case .valid(let readBack, _) = VisionSlotRules.readInfinite(directory, ops: ops), readBack == updated,
                  (readBack.cursors[streamKey] ?? 1) > n else { return Step.pending }
            return resolve(hold, status: VisionHoldResolution.retired, directory: directory, ops: ops)
                ? Step.retired([VisionSlotNames.infiniteFile]) : Step.pending
        }
        // 4. `infinite.json` committed, history missing.
        guard !historyDone, advanced, VisionSlotRules.highestSeq(outcomes.history) < VisionBounds.counterCap else {
            return Step.pending
        }
        let pre: InfiniteStats = t.preStats
        let record: HistoryRecord
        if hold.outcome == HistoryOutcome.skipped {
            guard bucket.completed == pre.completed, bucket.bestStreak == pre.bestStreak,
                  bucket.bestSeconds == pre.bestSeconds, bucket.totalSeconds == pre.totalSeconds,
                  bucket.currentStreak == 0 else { return Step.pending }
            record = HistoryRecord(outcome: HistoryOutcome.skipped, request: request, baseSeedHex: t.baseSeedHex,
                                   startedAt: t.startedAt, endedAt: t.endedAt, seconds: t.seconds,
                                   mistakes: t.mistakes, hints: t.hints, assisted: t.assisted,
                                   errorHints: t.errorHints, newBest: false, streak: 0)
        } else {
            let floor: Int = max(1, t.seconds)
            let delta: Int = bucket.totalSeconds - pre.totalSeconds
            guard bucket.completed == pre.completed + 1, delta >= floor, delta <= floor + 5,
                  delta <= VisionBounds.counterCap else { return Step.pending }
            if t.assisted {
                guard bucket.currentStreak == 0, bucket.bestStreak == pre.bestStreak else { return Step.pending }
            } else {
                guard bucket.currentStreak == pre.currentStreak + 1,
                      bucket.bestStreak == max(pre.bestStreak, pre.currentStreak + 1) else { return Step.pending }
            }
            let newBest: Bool = pre.bestSeconds <= 0 || delta < pre.bestSeconds
            guard bucket.bestSeconds == (newBest ? delta : pre.bestSeconds) else { return Step.pending }
            record = HistoryRecord(outcome: HistoryOutcome.completed, request: request, baseSeedHex: t.baseSeedHex,
                                   startedAt: t.startedAt, endedAt: t.endedAt, seconds: delta,
                                   mistakes: t.mistakes, hints: t.hints, assisted: t.assisted,
                                   errorHints: t.errorHints, newBest: newBest, streak: bucket.currentStreak)
        }
        var log: HistoryLog = outcomes.history
        log.append(record)
        guard let encoded = log.encoded(), store.write(encoded, to: VisionSlotNames.historyFile) else {
            return Step.pending
        }
        guard case .valid(let readBack, _) = VisionSlotRules.readHistory(directory, ops: ops),
              readBack.records == log.records, readBack.containsEnded(request, outcome: hold.outcome) else {
            return Step.pending
        }
        return resolve(hold, status: VisionHoldResolution.retired, directory: directory, ops: ops)
            ? Step.retired([VisionSlotNames.historyFile]) : Step.pending
    }

    /// Room in `bucket` for one more completion of `seconds` (§3.1.4 arithmetic).
    static func headroom(_ bucket: InfiniteStats, seconds: Int, assisted: Bool) -> Bool {
        let cap: Int = VisionBounds.counterCap
        guard seconds >= 0, seconds < cap, bucket.completed < cap else { return false }
        if !assisted && bucket.currentStreak >= cap { return false }
        return bucket.totalSeconds <= VisionBounds.totalSecondsCap - cap
    }

    /// Publishes `<hold>.resolved` create-only.
    static func resolve(_ hold: VisionHoldName, status: String, directory: URL, ops: VisionFileOps) -> Bool {
        let encoder: JSONEncoder = JSONEncoder()
        encoder.outputFormatting = [JSONEncoder.OutputFormatting.sortedKeys]
        guard let data = try? encoder.encode(VisionHoldResolution(status: status)) else { return false }
        return VisionPublish.exclusive(data, as: hold.name + VisionSlotNames.resolvedSuffix, in: directory, ops: ops)
    }
}

// MARK: - The session's ownership of a live save

/// The bytes a session owns in one live name (§3.1.4 "Guard every live write").
@MainActor
final class VisionSlotLease {
    let fileName: String
    let request: GenerationRequest
    /// The exact last confirmed live bytes.
    fileprivate(set) var expected: Data
    /// False once a check failed: the session never writes again.
    fileprivate(set) var isWritable: Bool = true

    init(fileName: String, request: GenerationRequest, expected: Data) {
        self.fileName = fileName
        self.request = request
        self.expected = expected
    }
}

/// An admission decision (§3.1.4 "Admission and attach").
enum VisionAdmission: Equatable {
    /// A new puzzle may be generated for this request into the vacant live name.
    case generate(GenerationRequest)
    /// The live save may be resumed: its decoded save and its exact, preserved bytes.
    case resume(SaveGame, Data)
    case refused
}

/// What a recorded outcome (Classic completion, Infinite Skip or completion) came to.
enum VisionOutcomeResult: Equatable {
    /// Both outcomes verified on disk and the live name vacant: the successor may be admitted.
    case retired
    /// The shared action ran but its outcome could not be verified: the predecessor stays held (Infinite) or live
    /// (Classic), its stream and the store's outcome gate are blocked.
    case unverified
    /// Refused before any shared outcome call; nothing was moved.
    case refused
}

/// A completing input of an Infinite game (§3.1.4 "Keep an Infinite predecessor in a hold").
enum VisionCompletingAction: Equatable {
    /// Select `cell`, then enter `digit` (also each `-vision-complete` input).
    case entry(cell: Int, digit: Int)
    /// The pre-S6 `hint()`.
    case hint
    case undo
    /// 「填入」 of 讲解 (S6): the shared `applyExplainedStep()`, which fills the current chapter's cell
    /// (`GameModel.explainApplyCell`) as a counted hint and marks the game assisted.
    case explainApply
}

// MARK: - The prepared store's guard

/// The runtime half of the prepared store: protections, the outcome gate, the last verified `progress.json`, the
/// slots refused for this process, admission, guarded writes and recorded outcomes. One per prepared store.
@MainActor
final class VisionSlotGuard {
    let store: FileStore
    let prepared: VisionPreparedStore
    /// Replaceable by tests (fault hooks).
    var ops: VisionFileOps
    /// The clock of archive names and transaction times.
    var now: () -> Date = { () -> Date in Date() }

    /// Closed after any unverified outcome, or at launch while a hold is pending.
    private(set) var isOutcomeGateOpen: Bool
    /// False when the migration is incomplete: no persistent level attachment this launch.
    let levelAttachAllowed: Bool
    /// Live names refused for persistent (re)attachment for the rest of the process.
    private(set) var blockedNames: Set<String> = []
    private(set) var verifiedProgress: VisionProgressDisk
    /// The five live names and `progress.json`: protected in the shared store outside authorized writes.
    let ownedNames: Set<String>
    /// The names the shared model protects for an incomplete migration (never unprotected here).
    private(set) var migrationNames: Set<String> = []
    /// Bytes this process verified as written by its own session, per live name (no new archive needed).
    private var ownBytes: [String: Data] = [:]

    init(prepared: VisionPreparedStore, ops: VisionFileOps = VisionFileOps.standard) {
        self.store = prepared.store
        self.prepared = prepared
        self.ops = ops
        self.isOutcomeGateOpen = prepared.pendingHolds.isEmpty
        self.levelAttachAllowed = !prepared.migrationIncomplete
        self.verifiedProgress = prepared.progressState
        var owned: Set<String> = Set(VisionSlotNames.liveNames)
        owned.insert(VisionSlotNames.progressFile)
        self.ownedNames = owned
        var blocked: Set<String> = []
        for preset in prepared.blockedPresets {
            blocked.insert(VisionSlotNames.presetFileName(preset))
        }
        self.blockedNames = blocked
    }

    var directory: URL {
        return store.directory
    }

    private func url(_ name: String) -> URL {
        return VisionSlotRules.url(name, in: store.directory)
    }

    /// Puts the owned names into `FileStore.protectedNames` (a union: existing protections stay).
    func protectOwnedNames() {
        store.protectedNames.formUnion(ownedNames)
    }

    /// Called right after the shared `AppModel` opened the store: records the migration protections it set,
    /// protects the owned names again and, in a fresh directory, adopts what the shared initializer seeded
    /// (UI-test fixtures) as verified state.
    func didOpen(app: AppModel) {
        if prepared.migrationIncomplete {
            // `AppModel.init` replaced the protections with the legacy files its migration still needs.
            migrationNames = store.protectedNames
        }
        protectOwnedNames()
        guard prepared.isFreshDirectory else { return }
        switch VisionSlotRules.readProgress(directory, ops: ops) {
        case .absent:
            verifiedProgress = VisionProgressDisk.absent
        case .valid(let progress, let data):
            verifiedProgress = VisionProgressDisk.verified(data, progress)
        case .unsafe:
            closeOutcomeGate()
        }
        for name in VisionSlotNames.liveNames {
            switch ops.probe(url(name)) {
            case .absent:
                break
            case .file(let data):
                if VisionPublish.preserve(data, live: name, in: directory, now: now(), ops: ops) == nil {
                    blockedNames.insert(name)
                }
            case .unsafe:
                blockedNames.insert(name)
            }
        }
    }

    // MARK: Gate and protections

    func closeOutcomeGate() {
        if isOutcomeGateOpen {
            isOutcomeGateOpen = false
        }
    }

    func block(_ name: String) {
        blockedNames.insert(name)
    }

    /// Runs `body` with only `names` (owned, not migration-protected) taken out of `FileStore.protectedNames`, then
    /// restores the prior set. Synchronous: no suspension inside.
    func withUnprotected<T>(_ names: [String], _ body: () -> T) -> T {
        let prior: Set<String> = store.protectedNames
        var open: Set<String> = prior
        for name in names where ownedNames.contains(name) && !migrationNames.contains(name) {
            open.remove(name)
        }
        store.protectedNames = open
        let result: T = body()
        store.protectedNames = prior
        return result
    }

    // MARK: Level progress

    /// `progress.json` on disk is still the last verified state, and that state is the shared store's.
    func progressMatchesVerified(app: AppModel) -> Bool {
        let disk: VisionRead<LevelProgress> = VisionSlotRules.readProgress(directory, ops: ops)
        switch (disk, verifiedProgress) {
        case (.absent, .absent):
            return app.progress.progress.records.isEmpty
        case (.valid(let progress, let data), .verified(let bytes, let decoded)):
            return data == bytes && progress == decoded && app.progress.progress == decoded
        default:
            return false
        }
    }

    /// After an authorized `progress.json` mutation: the disk is the shared store's state. Advances the verified
    /// state; false (gate closed) otherwise.
    private func adoptProgress(app: AppModel) -> Bool {
        guard case .valid(let progress, let data) = VisionSlotRules.readProgress(directory, ops: ops),
              progress == app.progress.progress else {
            closeOutcomeGate()
            return false
        }
        verifiedProgress = VisionProgressDisk.verified(data, progress)
        return true
    }

    /// `markPlayed` for a generated level under the progress guard (§3.1.4 "Admission and attach"). Skipped while
    /// the gate is closed. False when `progress.json` did not match or could not be verified (gate closed).
    func markLevelPlayed(_ request: GenerationRequest, app: AppModel) -> Bool {
        guard isOutcomeGateOpen else { return true }
        guard case .level(let n) = request.source, let preset = request.difficulty.preset else { return true }
        guard progressMatchesVerified(app: app) else {
            closeOutcomeGate()
            return false
        }
        if app.progress.record(mode: request.mode, preset: preset, level: n) != nil {
            return true
        }
        withUnprotected([VisionSlotNames.progressFile]) { () -> Void in
            app.progress.markPlayed(mode: request.mode, preset: preset, level: n)
        }
        return adoptProgress(app: app)
    }

    // MARK: Level admission

    /// The level slot as the hub's policy sees it (no writes).
    enum LevelSlot: Equatable {
        case vacant
        case resumable(GenerationRequest)
        case unusable
    }

    func levelSlot() -> LevelSlot {
        let name: String = SaveSlot.mainFileName
        guard levelAttachAllowed, !blockedNames.contains(name) else { return LevelSlot.unusable }
        switch ops.probe(url(name)) {
        case .absent:
            return LevelSlot.vacant
        case .file(let data):
            guard let save = VisionSlotRules.checkedSave(data), VisionSlotRules.isEligibleLevel(save) else {
                return LevelSlot.unusable
            }
            return LevelSlot.resumable(save.request)
        case .unsafe:
            return LevelSlot.unusable
        }
    }

    /// Admission of a classic level launch at its final attach.
    func admitLevel(_ launch: GameLaunch, app: AppModel) -> VisionAdmission {
        let name: String = SaveSlot.mainFileName
        guard levelAttachAllowed, !blockedNames.contains(name) else { return VisionAdmission.refused }
        switch launch {
        case .generate(let request):
            guard VisionPlayPolicy.isClassicLevel(request), ops.probe(url(name)) == VisionEntry.absent else {
                return VisionAdmission.refused
            }
            return VisionAdmission.generate(request)
        case .resume(let slot):
            guard slot == SaveSlot.main else { return VisionAdmission.refused }
            return admitResume(name, app: app, eligible: { (save: SaveGame) -> Bool in
                VisionSlotRules.isEligibleLevel(save)
            })
        case .fixture:
            return VisionAdmission.refused
        }
    }

    /// Re-reads the live name, validates it with `eligible` and makes sure its bytes have a preserved copy.
    private func admitResume(_ name: String, app: AppModel, eligible: (SaveGame) -> Bool) -> VisionAdmission {
        guard case .file(let data) = ops.probe(url(name)), let save = VisionSlotRules.checkedSave(data),
              eligible(save) else {
            return VisionAdmission.refused
        }
        if ownBytes[name] != data {
            guard VisionPublish.preserve(data, live: name, in: directory, now: now(), ops: ops) != nil else {
                blockedNames.insert(name)
                return VisionAdmission.refused
            }
        }
        return VisionAdmission.resume(save, data)
    }

    // MARK: Infinite admission (S1a: exercised directly; S1b wires it to the picker)

    /// The admission of the classic preset stream `preset`: a validated resume, a generation at the validated disk
    /// cursor, or a refusal. Reads disk for the outcomes, the evidence and the live name.
    func admitInfinite(_ preset: Preset, app: AppModel) -> VisionAdmission {
        let live: String = VisionSlotNames.presetFileName(preset)
        guard !prepared.isFallback, levelAttachAllowed, !blockedNames.contains(live) else {
            return VisionAdmission.refused
        }
        guard let outcomes = VisionSlotRules.readOutcomes(directory, ops: ops),
              outcomes.infinite == app.infinite.progress, outcomes.history.records == app.history.log.records else {
            return VisionAdmission.refused
        }
        let facts: VisionStreamFacts = VisionSlotRules.streamFacts(preset, directory: directory,
                                                                     infinite: outcomes.infinite,
                                                                     infiniteExists: outcomes.infiniteExists,
                                                                     history: outcomes.history, ops: ops)
        guard !facts.isBlocked else { return VisionAdmission.refused }
        switch ops.probe(url(live)) {
        case .absent:
            let index: Int = facts.generationIndex
            guard index >= 1, index < VisionBounds.counterCap else { return VisionAdmission.refused }
            return VisionAdmission.generate(VisionSlotNames.presetRequest(preset, index: index))
        case .file:
            return admitResume(live, app: app, eligible: { (save: SaveGame) -> Bool in
                VisionSlotRules.isEligibleStreamSave(save, preset: preset, live: live, facts: facts,
                                                     history: outcomes.history)
            })
        case .unsafe:
            return VisionAdmission.refused
        }
    }

    // MARK: Attach

    /// Attaches an admitted resume: the model is built from the disk snapshot, registered in the shared cache with
    /// the live name still protected, and the session owns exactly those bytes. nil when the bytes changed since
    /// admission (the name is then refused for the process).
    func attachResume(_ save: SaveGame, data: Data, app: AppModel) -> (GameModel, VisionSlotLease)? {
        let name: String = SaveSlot.fileName(SaveSlot.key(for: save.request))
        guard ownedNames.contains(name), ops.probe(url(name)) == VisionEntry.file(data) else {
            blockedNames.insert(name)
            return nil
        }
        let model: GameModel = GameModel.fromSave(save, app: app)
        app.storeSave(save, refreshRecent: true)
        guard ops.probe(url(name)) == VisionEntry.file(data) else {
            blockedNames.insert(name)
            return nil
        }
        return (model, VisionSlotLease(fileName: name, request: save.request, expected: data))
    }

    /// Publishes the first snapshot of a new game (generated, or a recording fixture) create-only into its vacant
    /// live name and registers it in the shared cache. The lease, nil when the name was not vacant or the
    /// publication failed (nothing of the existing entry is touched).
    func publishFirstSave(_ game: GameModel, app: AppModel) -> VisionSlotLease? {
        let snapshot: SaveGame = game.snapshot()
        let name: String = SaveSlot.fileName(SaveSlot.key(for: snapshot.request))
        guard ownedNames.contains(name), !blockedNames.contains(name),
              let data = try? SaveCodec.encode(snapshot) else { return nil }
        guard VisionPublish.exclusive(data, as: name, in: directory, ops: ops) else { return nil }
        app.storeSave(snapshot, refreshRecent: true)
        guard ops.probe(url(name)) == VisionEntry.file(data) else {
            blockedNames.insert(name)
            return nil
        }
        ownBytes[name] = data
        return VisionSlotLease(fileName: name, request: snapshot.request, expected: data)
    }

    /// A recording fixture whose slot already holds exactly its snapshot: owned as a resume, if those bytes have a
    /// preserved copy.
    func adoptIdenticalSave(_ game: GameModel) -> VisionSlotLease? {
        let snapshot: SaveGame = game.snapshot()
        let name: String = SaveSlot.fileName(SaveSlot.key(for: snapshot.request))
        guard ownedNames.contains(name), !blockedNames.contains(name),
              case .file(let data) = ops.probe(url(name)), let decoded = SaveCodec.decode(data),
              decoded.request == snapshot.request, decoded.state == snapshot.state else { return nil }
        guard VisionPublish.preserve(data, live: name, in: directory, now: now(), ops: ops) != nil else { return nil }
        return VisionSlotLease(fileName: name, request: snapshot.request, expected: data)
    }

    // MARK: Guarded writes

    /// Revokes `lease`: no more writes, and its name is refused for the process.
    func revoke(_ lease: VisionSlotLease) {
        lease.isWritable = false
        blockedNames.insert(lease.fileName)
    }

    /// The live name still holds exactly the owned bytes.
    func ownsLive(_ lease: VisionSlotLease) -> Bool {
        return lease.isWritable && ops.probe(url(lease.fileName)) == VisionEntry.file(lease.expected)
    }

    /// Runs an action of the shared game that may save it (entry, notes, erase, Undo, restart, hint, pause,
    /// checkpoint). Before: the live name must hold exactly the owned bytes. During: only that name is
    /// unprotected. After: a successful write must read back as the encoded shared cache entry, which becomes the
    /// owned bytes; no write leaves the expectation only if the disk still matches it. False (lease revoked, `body`
    /// possibly not run) on any failure.
    @discardableResult
    func performWrite(_ lease: VisionSlotLease, app: AppModel, _ body: () -> Void) -> Bool {
        guard ownsLive(lease) else {
            revoke(lease)
            return false
        }
        let before: Int = store.writeCounts[lease.fileName] ?? 0
        withUnprotected([lease.fileName], body)
        let after: Int = store.writeCounts[lease.fileName] ?? 0
        let disk: VisionEntry = ops.probe(url(lease.fileName))
        if after > before {
            guard case .file(let written) = disk, let cached = app.loadSave(SaveSlot.key(for: lease.request)),
                  cached.request == lease.request, let encoded = try? SaveCodec.encode(cached),
                  encoded == written else {
                revoke(lease)
                return false
            }
            lease.expected = written
            ownBytes[lease.fileName] = written
            return true
        }
        guard disk == VisionEntry.file(lease.expected) else {
            revoke(lease)
            return false
        }
        return true
    }

    // MARK: Arithmetic

    /// The outcome files on disk agree with the shared stores and leave room for one more history record.
    private func outcomesAgree(app: AppModel) -> (infinite: InfiniteProgress, history: HistoryLog)? {
        guard let outcomes = VisionSlotRules.readOutcomes(directory, ops: ops),
              outcomes.infinite == app.infinite.progress, outcomes.history.records == app.history.log.records,
              VisionSlotRules.highestSeq(outcomes.history) < VisionBounds.counterCap else { return nil }
        return (infinite: outcomes.infinite, history: outcomes.history)
    }

    // MARK: Classic level completion

    /// A level-completing action (§3.1.4 "Keep the latest Classic predecessor"): ownership, the gate, arithmetic
    /// and `progress.json` are checked first; `current.json` stays protected through the shared completion and
    /// only `progress.json` is opened; both outcome files must read back as the shared stores; then the latest
    /// live bytes move to an `original-slot-*` archive and the level slot is vacant.
    func completeLevel(_ game: GameModel, lease: VisionSlotLease, app: AppModel,
                       _ body: () -> Void) -> VisionOutcomeResult {
        guard ownsLive(lease) else {
            revoke(lease)
            return VisionOutcomeResult.refused
        }
        guard isOutcomeGateOpen else { return VisionOutcomeResult.refused }
        let cap: Int = VisionBounds.counterCap
        guard outcomesAgree(app: app) != nil, game.elapsed(at: now()) < cap, game.state.hintsUsed < cap else {
            return VisionOutcomeResult.refused
        }
        guard progressMatchesVerified(app: app) else {
            closeOutcomeGate()
            revoke(lease)
            return VisionOutcomeResult.refused
        }
        let historyBefore: Int = store.writeCounts[VisionSlotNames.historyFile] ?? 0
        let progressBefore: Int = store.writeCounts[VisionSlotNames.progressFile] ?? 0
        withUnprotected([VisionSlotNames.progressFile], body)
        guard game.isCompleted else {
            // Not a completion after all: an ordinary write attempt under protection (nothing was saved).
            return ownsLive(lease) ? VisionOutcomeResult.refused : VisionOutcomeResult.unverified
        }
        let historyWritten: Bool = (store.writeCounts[VisionSlotNames.historyFile] ?? 0) > historyBefore
        let progressWritten: Bool = (store.writeCounts[VisionSlotNames.progressFile] ?? 0) > progressBefore
        guard historyWritten, progressWritten, outcomesAgree(app: app) != nil, adoptProgress(app: app) else {
            closeOutcomeGate()
            revoke(lease)
            return VisionOutcomeResult.unverified
        }
        guard ownsLive(lease), VisionPublish.move(lease.fileName, prefix: VisionSlotNames.originalPrefix,
                                                  expected: lease.expected, in: directory, now: now(),
                                                  ops: ops) != nil else {
            closeOutcomeGate()
            revoke(lease)
            return VisionOutcomeResult.unverified
        }
        lease.isWritable = false
        ownBytes[lease.fileName] = nil
        return VisionOutcomeResult.retired
    }

    // MARK: Infinite holds

    /// 「跳过」 of an Infinite game through a hold: the owned live save is renamed to a hold, the game closed and its
    /// snapshot recorded in a `.tx` sidecar, then the shared `skipInfinite` runs with the live name protected, and
    /// the outcome is verified before the hold is marked retired. On failure the successor route the shared action
    /// pushed is taken off again.
    func skipInfinite(_ game: GameModel, lease: VisionSlotLease, app: AppModel) -> VisionOutcomeResult {
        guard let preset = VisionSlotRules.preset(ofStream: game.request), game.request == lease.request,
              !game.isCompleted, !game.isClosed, let n = VisionSlotRules.infiniteIndex(game.request) else {
            return VisionOutcomeResult.refused
        }
        guard ownsLive(lease) else {
            revoke(lease)
            return VisionOutcomeResult.refused
        }
        guard isOutcomeGateOpen, n < VisionBounds.counterCap,
              let outcomes = outcomesAgree(app: app) else { return VisionOutcomeResult.refused }
        guard let hold = makeHold(lease, outcome: HistoryOutcome.skipped) else { return VisionOutcomeResult.refused }
        game.close()
        let snapshot: SaveGame = game.snapshot()
        let tx: VisionHoldTx = transaction(lease: lease, preset: preset, outcome: HistoryOutcome.skipped,
                                           baseSeedHex: snapshot.baseSeedHex, startedAt: snapshot.startedAt,
                                           seconds: snapshot.elapsedSeconds, mistakes: snapshot.state.mistakes,
                                           hints: snapshot.state.hintsUsed, assisted: snapshot.isAssisted,
                                           app: app, outcomes: outcomes.infinite)
        guard publish(tx, for: hold) else {
            holdFailed(lease)
            return VisionOutcomeResult.unverified
        }
        let pathBefore: [Route] = app.path
        app.skipInfinite(game.request, record: true, snapshot: snapshot)
        guard verifyRetirement(hold, request: game.request, app: app) else {
            holdFailed(lease)
            app.path = pathBefore
            app.leaveGame()
            return VisionOutcomeResult.unverified
        }
        return VisionOutcomeResult.retired
    }

    /// A completing input of an Infinite game through a hold (pre-S6 hint, entry, Undo, each auto-complete input).
    /// `.refused` without any change when the action does not complete the game or a check fails first.
    func completeInfinite(_ game: GameModel, lease: VisionSlotLease, app: AppModel,
                          action: VisionCompletingAction) -> VisionOutcomeResult {
        guard let preset = VisionSlotRules.preset(ofStream: game.request), game.request == lease.request,
              !game.isCompleted, !game.isClosed, let n = VisionSlotRules.infiniteIndex(game.request) else {
            return VisionOutcomeResult.refused
        }
        guard let predicted = VisionSlotGuard.predict(action, game: game), predicted.state.isComplete else {
            return VisionOutcomeResult.refused
        }
        guard ownsLive(lease) else {
            revoke(lease)
            return VisionOutcomeResult.refused
        }
        let cap: Int = VisionBounds.counterCap
        let seconds: Int = game.elapsed(at: now())
        guard isOutcomeGateOpen, n < cap, seconds >= 0, seconds < cap, predicted.state.hintsUsed <= cap,
              let outcomes = outcomesAgree(app: app) else { return VisionOutcomeResult.refused }
        let bucket: InfiniteStats = outcomes.infinite.stats(mode: GameMode.classic,
                                                            difficulty: Difficulty.preset(preset))
        guard VisionHoldReconciler.headroom(bucket, seconds: seconds, assisted: predicted.assisted) else {
            return VisionOutcomeResult.refused
        }
        guard let hold = makeHold(lease, outcome: HistoryOutcome.completed) else { return VisionOutcomeResult.refused }
        let tx: VisionHoldTx = transaction(lease: lease, preset: preset, outcome: HistoryOutcome.completed,
                                           baseSeedHex: SaveGame.hex(game.baseSeed), startedAt: game.startedAt,
                                           seconds: seconds, mistakes: predicted.state.mistakes,
                                           hints: predicted.state.hintsUsed, assisted: predicted.assisted,
                                           app: app, outcomes: outcomes.infinite)
        guard publish(tx, for: hold) else {
            holdFailed(lease)
            return VisionOutcomeResult.unverified
        }
        VisionSlotGuard.apply(action, to: game)
        guard game.isCompleted, verifyRetirement(hold, request: game.request, app: app) else {
            holdFailed(lease)
            return VisionOutcomeResult.unverified
        }
        return VisionOutcomeResult.retired
    }

    /// The state an action would leave, computed on a copy with the shared rules, and the `assisted` flag after it.
    static func predict(_ action: VisionCompletingAction, game: GameModel) -> (state: GameState, assisted: Bool)? {
        var copy: GameState = game.state
        switch action {
        case .entry(let cell, let digit):
            guard !game.noteMode, cell >= 0, cell < 81, digit >= 1, digit <= 9 else { return nil }
            _ = copy.setValue(UInt8(digit), at: cell, countMistake: true)
            return (state: copy, assisted: game.assisted)
        case .hint:
            guard copy.hint(preferred: game.selected) != nil else { return nil }
            return (state: copy, assisted: true)
        case .undo:
            guard copy.undo() != nil else { return nil }
            return (state: copy, assisted: game.assisted)
        case .explainApply:
            guard let target = game.explainApplyCell, copy.hint(preferred: target) != nil else { return nil }
            return (state: copy, assisted: true)
        }
    }

    /// Runs `action` on the shared game.
    static func apply(_ action: VisionCompletingAction, to game: GameModel) {
        switch action {
        case .entry(let cell, let digit):
            game.select(cell)
            game.input(digit: digit)
        case .hint:
            game.hint()
        case .undo:
            game.undo()
        case .explainApply:
            game.applyExplainedStep()
        }
    }

    /// Renames the owned live save to a new hold and checks the held bytes. nil when the rename failed (the live
    /// bytes are intact) or the held bytes are not the owned ones (gate closed, stream blocked).
    private func makeHold(_ lease: VisionSlotLease, outcome: HistoryOutcome) -> VisionHoldName? {
        let name: String = VisionHoldName.make(outcome: outcome, live: lease.fileName)
        do {
            try ops.renameExclusive(url(lease.fileName), url(name))
        } catch {
            return nil
        }
        guard ops.probe(url(name)) == VisionEntry.file(lease.expected) else {
            holdFailed(lease)
            return nil
        }
        lease.isWritable = false
        ownBytes[lease.fileName] = nil
        return VisionHoldName(name: name, outcome: outcome, live: lease.fileName)
    }

    private func holdFailed(_ lease: VisionSlotLease) {
        closeOutcomeGate()
        revoke(lease)
    }

    private func transaction(lease: VisionSlotLease, preset: Preset, outcome: HistoryOutcome, baseSeedHex: String,
                             startedAt: Int?, seconds: Int, mistakes: Int, hints: Int, assisted: Bool,
                             app: AppModel, outcomes: InfiniteProgress) -> VisionHoldTx {
        let difficulty: Difficulty = Difficulty.preset(preset)
        return VisionHoldTx(txID: UUID().uuidString, streamKey: VisionSlotNames.streamKey(preset),
                            slotFileName: lease.fileName, request: lease.request, outcome: outcome,
                            baseSeedHex: baseSeedHex, startedAt: startedAt, endedAt: AppModel.nowSeconds(),
                            seconds: seconds, mistakes: mistakes, hints: hints, assisted: assisted,
                            errorHints: app.settings.highlightErrors,
                            preCursor: outcomes.cursor(mode: GameMode.classic, difficulty: difficulty),
                            preStats: outcomes.stats(mode: GameMode.classic, difficulty: difficulty))
    }

    private func publish(_ tx: VisionHoldTx, for hold: VisionHoldName) -> Bool {
        let encoder: JSONEncoder = JSONEncoder()
        encoder.outputFormatting = [JSONEncoder.OutputFormatting.sortedKeys]
        guard let data = try? encoder.encode(tx) else { return false }
        return VisionPublish.exclusive(data, as: hold.name + VisionSlotNames.txSuffix, in: directory, ops: ops)
    }

    /// Both outcomes of `request` on disk, agreeing with the shared stores, and the live name vacant: the hold is
    /// marked `retired`.
    private func verifyRetirement(_ hold: VisionHoldName, request: GenerationRequest, app: AppModel) -> Bool {
        guard let n = VisionSlotRules.infiniteIndex(request),
              let outcomes = VisionSlotRules.readOutcomes(directory, ops: ops),
              outcomes.infinite == app.infinite.progress, outcomes.history.records == app.history.log.records else {
            return false
        }
        let other: HistoryOutcome = hold.outcome == HistoryOutcome.completed ? HistoryOutcome.skipped
            : HistoryOutcome.completed
        guard outcomes.infinite.cursor(mode: request.mode, difficulty: request.difficulty) > n,
              outcomes.history.containsEnded(request, outcome: hold.outcome),
              !outcomes.history.containsEnded(request, outcome: other),
              ops.probe(url(hold.live)) == VisionEntry.absent else { return false }
        return VisionHoldReconciler.resolve(hold, status: VisionHoldResolution.retired, directory: directory, ops: ops)
    }
}
