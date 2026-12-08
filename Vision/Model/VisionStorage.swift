import Foundation
import SudokuCore

/// The classic-only rules of the first Vision cut against the shared model (PLAN-visionos §7.4), and the creation of
/// the app's `AppModel`. Nothing here edits shared code; the rules are applied around it.
@MainActor
enum VisionStorage {
    /// Prefix of a parked killer save. `SaveSlot.key(fromFileName:)` knows only `current.json` and `save-*.json`, so
    /// the slot scan of `AppModel` ignores these files.
    nonisolated static let parkedPrefix: String = "parked-killer-"

    /// Prefix of a parked infinite slot file (`parked-slot-<unix time>[-n]-<original name>`), ignored by the slot scan
    /// for the same reason.
    nonisolated static let parkedSlotPrefix: String = "parked-slot-"

    /// Prefix of a parked legacy random save (`parked-legacy-current-<unix time>[-n].json`), ignored by the slot scan
    /// for the same reason. It shares no prefix with the other two kinds of parked file.
    nonisolated static let parkedLegacyPrefix: String = "parked-legacy-"

    /// `FileManager.moveItem`: fails when the target exists, never replaces a file. The parking functions take the
    /// move as a parameter so that tests can make it fail.
    nonisolated static func moveItem(_ source: URL, _ target: URL) throws {
        try FileManager.default.moveItem(at: source, to: target)
    }

    /// §7.4 rule 2: a killer game found in the level slot (`current.json`, shared by both modes) is renamed to a
    /// parked file name before `AppModel` exists, so classic play can neither resume it, overwrite it, nor record
    /// it as abandoned. Nothing is deleted and no existing parked file is ever replaced.
    ///
    /// The mode is read leniently (`request.mode` of the JSON), so a killer save this build cannot fully decode (a
    /// newer schema, say) is parked too instead of being quarantined as unreadable by the slot scan.
    ///
    /// `.failed` means a killer save is still in the level slot: the shared model must not open this directory
    /// (`prepareStore`).
    nonisolated static func parkKillerLevelSlot(in directory: URL, now: Date = Date(),
                                                move: (URL, URL) throws -> Void = VisionStorage.moveItem)
        -> VisionParkOutcome {
        let source: URL = directory.appendingPathComponent(SaveSlot.mainFileName, isDirectory: false)
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return VisionParkOutcome.nothingToPark }
        guard savedMode(data) == GameMode.killer.rawValue else { return VisionParkOutcome.nothingToPark }
        let stem: String = parkedPrefix + "current-" + String(Int(now.timeIntervalSince1970))
        if let name = park(source, in: directory, stem: stem, tail: ".json", move: move) {
            return VisionParkOutcome.parked(name)
        }
        return VisionParkOutcome.failed
    }

    /// §11 (classic levels only): a legacy v0.1 random game found in the level slot is renamed to a parked file name
    /// before `AppModel` exists. The shared codec still reads such a save and keeps it in the level slot
    /// (`SaveSlot.key(for:)` maps `.random` to the main slot), where the slice can neither show it (it is not a
    /// level) nor start a level (that would overwrite it and record it as abandoned): the hub would have nothing to
    /// play. Parked, it keeps its bytes under a distinct name and the level slot is free.
    ///
    /// The source is read leniently (`request.source.kind` of the JSON), like the killer mode above. A killer save is
    /// never parked here: `prepareStore` parks it first, under its own prefix.
    ///
    /// `.failed` means the random save is still in the level slot: the shared model must not open this directory
    /// (`prepareStore`).
    nonisolated static func parkLegacyRandomLevelSlot(in directory: URL, now: Date = Date(),
                                                      move: (URL, URL) throws -> Void = VisionStorage.moveItem)
        -> VisionParkOutcome {
        let source: URL = directory.appendingPathComponent(SaveSlot.mainFileName, isDirectory: false)
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return VisionParkOutcome.nothingToPark }
        guard savedMode(data) != GameMode.killer.rawValue else { return VisionParkOutcome.nothingToPark }
        guard savedSourceKind(data) == legacyRandomKind else { return VisionParkOutcome.nothingToPark }
        let stem: String = parkedLegacyPrefix + "current-" + String(Int(now.timeIntervalSince1970))
        if let name = park(source, in: directory, stem: stem, tail: ".json", move: move) {
            return VisionParkOutcome.parked(name)
        }
        return VisionParkOutcome.failed
    }

    /// The JSON `request.source.kind` of a legacy random game (`SeedSource.random`).
    nonisolated static let legacyRandomKind: String = "random"

    /// `parkKillerLevelSlot` as the parked file's name: nil when nothing was parked (no file, a classic save, an
    /// unreadable file, or the move failed).
    @discardableResult
    nonisolated static func parkKillerLevelSave(in directory: URL, now: Date = Date()) -> String? {
        let outcome: VisionParkOutcome = parkKillerLevelSlot(in: directory, now: now, move: VisionStorage.moveItem)
        if case .parked(let name) = outcome {
            return name
        }
        return nil
    }

    /// Moves `source` to the first free name `<stem>[-n]<tail>` in `directory`. nil when the move failed or no
    /// name was free; the source is then where it was.
    nonisolated private static func park(_ source: URL, in directory: URL, stem: String, tail: String,
                                         move: (URL, URL) throws -> Void) -> String? {
        let fm: FileManager = FileManager.default
        var attempt: Int = 0
        while attempt < 1000 {
            let suffix: String = attempt == 0 ? "" : "-" + String(attempt)
            let name: String = stem + suffix + tail
            let target: URL = directory.appendingPathComponent(name, isDirectory: false)
            if !fm.fileExists(atPath: target.path) {
                do {
                    try move(source, target)
                    return name
                } catch {
                    NSLog("VisionStorage: could not park %@: %@", source.lastPathComponent,
                          error.localizedDescription)
                    return nil
                }
            }
            attempt += 1
        }
        return nil
    }

    /// The infinite slot files in `directory` (`save-<key>.json`, both modes), sorted. The first slice has no
    /// infinite play (§11), so every one of them is an excluded save: never resumed, written, deleted or renamed.
    nonisolated static func infiniteSlotFiles(in directory: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var list: [String] = []
        for name in names {
            if let key = SaveSlot.key(fromFileName: name), key != SaveSlot.main {
                list.append(name)
            }
        }
        return list.sorted()
    }

    /// The infinite slot files the Vision app does not play (Killer streams and classic custom streams): every
    /// `save-*.json` except the four classic preset slots, which `prepareStore` preflights by their own rules (S1a).
    nonisolated static func excludedSlotFiles(in directory: URL) -> [String] {
        let presets: Set<String> = Set(VisionSlotNames.presetFileNames)
        return infiniteSlotFiles(in: directory).filter { (name: String) -> Bool in !presets.contains(name) }
    }

    /// Parks every excluded slot file by rename (used only when `FileStore.protectedNames` cannot protect them,
    /// see `prepareStore`). Returns the parked names, nil as soon as one move fails (files parked before it stay
    /// parked; the others are where they were).
    nonisolated static func parkInfiniteSlots(in directory: URL, now: Date = Date(),
                                              move: (URL, URL) throws -> Void = VisionStorage.moveItem) -> [String]? {
        var parked: [String] = []
        let stem: String = parkedSlotPrefix + String(Int(now.timeIntervalSince1970))
        for name in excludedSlotFiles(in: directory) {
            let source: URL = directory.appendingPathComponent(name, isDirectory: false)
            guard let target = park(source, in: directory, stem: stem, tail: "-" + name, move: move) else {
                return nil
            }
            parked.append(target)
        }
        return parked
    }

    /// The raw `request.mode` of a save file, nil when the JSON has none.
    nonisolated private static func savedMode(_ data: Data) -> String? {
        struct Peek: Decodable {
            struct Request: Decodable {
                let mode: String
            }
            let request: Request
        }
        return (try? JSONDecoder().decode(Peek.self, from: data))?.request.mode
    }

    /// The raw `request.source.kind` of a save file ("level", "random", "infinite"), nil when the JSON has none.
    nonisolated private static func savedSourceKind(_ data: Data) -> String? {
        struct Peek: Decodable {
            struct Source: Decodable {
                let kind: String
            }
            struct Request: Decodable {
                let source: Source
            }
            let request: Request
        }
        return (try? JSONDecoder().decode(Peek.self, from: data))?.request.source.kind
    }

    /// Names of the parked legacy random saves in `directory`, sorted.
    nonisolated static func parkedLegacyFiles(in directory: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { (name: String) -> Bool in name.hasPrefix(parkedLegacyPrefix) }.sorted()
    }

    /// Names of the parked killer level saves in `directory`, sorted.
    nonisolated static func parkedFiles(in directory: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { (name: String) -> Bool in name.hasPrefix(parkedPrefix) }.sorted()
    }

    /// Names of the parked infinite slot files in `directory`, sorted.
    nonisolated static func parkedSlotFiles(in directory: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { (name: String) -> Bool in name.hasPrefix(parkedSlotPrefix) }.sorted()
    }

    /// Everything that must happen to a store before the shared `AppModel` opens it (§7.4 rule 2; S1a, plan
    /// learn-infinite v2 §3.1.3), in this order:
    ///
    /// 1. The level slot is probed without following a link: an entry that is not a readable regular file is moved
    ///    aside by exclusive rename (`parked-slot-<unique>-current.json`) before anything reads it. A killer game in
    ///    the level slot, then a legacy v0.1 random game, is parked by rename as before (`parked-killer-*`,
    ///    `parked-legacy-*`). If a park fails the directory is not opened at all; these steps write nothing else,
    ///    so a failed park leaves the directory byte for byte.
    /// 2. The shared v0.1 migration runs here first (`StoreMigration.migrate`, idempotent).
    /// 3. `progress.json`, `infinite.json` and `history.json` (with their `.unreadable` companions) are validated
    ///    without side effects: a malformed, out-of-range or newer file, or a missing file whose `.unreadable`
    ///    exists, means the directory is not opened (the shared stores would quarantine over an existing
    ///    quarantine or default the file).
    /// 4. Pending Infinite holds are reconciled (`VisionHoldReconciler`; no writes while the migration is
    ///    incomplete). A hold that stays pending blocks its stream and starts the outcome gate closed.
    /// 5. The five live names: an unsafe or ineligible entry is parked by exclusive rename; an eligible one stays and
    ///    gets a verified immutable `original-slot-*` copy (or reuses an identical one). While the migration is
    ///    incomplete every live preset entry is parked and the four preset streams are unavailable. A failed
    ///    preservation means the directory is not opened.
    /// 6. After a complete migration, a vacant available preset slot with exactly one eligible parked candidate gets
    ///    a create-only copy of it (two or more distinct candidates block the stream). Every live name is then
    ///    checked again before the shared scan.
    /// 7. The excluded infinite slot files (Killer, custom) are shielded from the shared launch scan as before:
    ///    protected in place after a complete migration, parked by rename while it is incomplete.
    ///
    /// "Not opened" means the session runs on a fresh temporary store (`isFallback`): the game is playable, nothing
    /// in the real directory is read, written, renamed or deleted by the shared model, and nothing of the session
    /// is kept. The next launch tries again.
    static func prepareStore(_ store: FileStore, now: Date = Date(),
                             move: (URL, URL) throws -> Void = VisionStorage.moveItem,
                             ops: VisionFileOps = VisionFileOps.standard) -> VisionPreparedStore {
        let directory: URL = store.directory
        var prepared: VisionPreparedStore = VisionPreparedStore(store: store)
        prepared.isFreshDirectory = VisionSlotRules.directoryNames(directory).isEmpty
        let main: String = SaveSlot.mainFileName
        if ops.probe(VisionSlotRules.url(main, in: directory)) == VisionEntry.unsafe {
            guard let name = VisionPublish.move(main, prefix: VisionSlotNames.parkedPrefix, expected: nil,
                                                in: directory, now: now, ops: ops) else {
                return fallback(prepared, reason: "the level slot is not a regular file and could not be moved aside")
            }
            prepared.parkedLive.append(name)
        }
        let level: VisionParkOutcome = parkKillerLevelSlot(in: directory, now: now, move: move)
        switch level {
        case .nothingToPark:
            break
        case .parked(let name):
            prepared.parkedLevelSave = name
        case .failed:
            return fallback(prepared, reason: "the killer game in the level slot could not be parked")
        }
        let legacy: VisionParkOutcome = parkLegacyRandomLevelSlot(in: directory, now: now, move: move)
        switch legacy {
        case .nothingToPark:
            break
        case .parked(let name):
            prepared.parkedLegacySave = name
        case .failed:
            return fallback(prepared, reason: "the legacy random game in the level slot could not be parked")
        }
        let migration: StoreMigrationResult = StoreMigration.migrate(directory: directory)
        prepared.migrationIncomplete = migration.isIncomplete

        switch VisionSlotRules.readProgress(directory, ops: ops) {
        case .absent:
            prepared.progressState = VisionProgressDisk.absent
        case .valid(let progress, let data):
            prepared.progressState = VisionProgressDisk.verified(data, progress)
        case .unsafe:
            return fallback(prepared, reason: "progress.json is not safe to open")
        }
        guard VisionSlotRules.readOutcomes(directory, ops: ops) != nil else {
            return fallback(prepared, reason: "infinite.json or history.json is not safe to open")
        }
        let reconciliation: VisionReconciliation = VisionHoldReconciler.reconcile(store,
                                                                                  writes: !migration.isIncomplete,
                                                                                  ops: ops)
        prepared.reconciliation = reconciliation
        prepared.pendingHolds = reconciliation.pending
        guard let outcomes = VisionSlotRules.readOutcomes(directory, ops: ops) else {
            return fallback(prepared, reason: "an outcome file is not safe to open after reconciliation")
        }
        var pendingSlots: Set<String> = []
        for name in reconciliation.pending {
            if let hold = VisionHoldName.parse(name) {
                pendingSlots.insert(hold.live)
            }
        }

        var expected: [String: VisionEntry] = [:]
        guard let mainEntry = preflightMain(&prepared, now: now, ops: ops) else {
            return fallback(prepared, reason: "the level save could not be preserved")
        }
        expected[main] = mainEntry
        var facts: [Preset: VisionStreamFacts] = [:]
        for preset in Preset.allCases {
            let live: String = VisionSlotNames.presetFileName(preset)
            let streamFacts: VisionStreamFacts = VisionSlotRules.streamFacts(preset, directory: directory,
                                                                               infinite: outcomes.infinite,
                                                                               infiniteExists: outcomes.infiniteExists,
                                                                               history: outcomes.history, ops: ops)
            facts[preset] = streamFacts
            if migration.isIncomplete || streamFacts.isBlocked || pendingSlots.contains(live) {
                prepared.blockedPresets.insert(preset)
            }
            guard let entry = preflightPreset(preset, facts: streamFacts, history: outcomes.history,
                                              prepared: &prepared, now: now, ops: ops) else {
                return fallback(prepared, reason: "a preset save could not be preserved")
            }
            expected[live] = entry
        }
        if !migration.isIncomplete {
            for preset in Preset.allCases where !prepared.blockedPresets.contains(preset) {
                let live: String = VisionSlotNames.presetFileName(preset)
                guard expected[live] == VisionEntry.absent, let streamFacts = facts[preset] else { continue }
                let candidates: [Data] = eligibleCandidates(preset, facts: streamFacts, history: outcomes.history,
                                                            directory: directory, ops: ops)
                if candidates.count == 1,
                   VisionPublish.exclusive(candidates[0], as: live, in: directory, ops: ops) {
                    expected[live] = VisionEntry.file(candidates[0])
                    prepared.restored.append(live)
                } else if !candidates.isEmpty {
                    // Ambiguous, or the copy could not be published: everything stays parked, the stream is
                    // unavailable.
                    // A competing entry that took the live name meanwhile is preflighted below.
                    prepared.blockedPresets.insert(preset)
                }
            }
        }
        // A live entry that appeared during the preflight is preserved before the shared scan sees it.
        for name in VisionSlotNames.liveNames {
            let seen: VisionEntry = ops.probe(VisionSlotRules.url(name, in: directory))
            if seen == expected[name] { continue }
            var entry: VisionEntry? = nil
            if name == main {
                entry = preflightMain(&prepared, now: now, ops: ops)
            } else if let preset = VisionSlotNames.preset(ofFileName: name), let streamFacts = facts[preset] {
                prepared.blockedPresets.insert(preset)
                entry = preflightPreset(preset, facts: streamFacts, history: outcomes.history,
                                        prepared: &prepared, now: now, ops: ops)
            }
            guard entry != nil, ops.probe(VisionSlotRules.url(name, in: directory)) == entry else {
                return fallback(prepared, reason: "a live save changed during the preflight")
            }
        }

        let slots: [String] = excludedSlotFiles(in: directory)
        if slots.isEmpty {
            return prepared
        }
        if !migration.isIncomplete {
            store.protectedNames.formUnion(slots)
            prepared.protectedSlots = slots
            return prepared
        }
        guard let parked = parkInfiniteSlots(in: directory, now: now, move: move) else {
            prepared.parkedSlots = parkedSlotFiles(in: directory)
            return fallback(prepared, reason: "an infinite slot could not be parked while the migration is incomplete")
        }
        prepared.parkedSlots = parked
        return prepared
    }

    /// The level slot (§3.1.3 (2)): an unfinished classic level in range stays and is preserved; anything else is
    /// parked by exclusive rename. The entry left in the slot, nil when preservation failed.
    private static func preflightMain(_ prepared: inout VisionPreparedStore, now: Date,
                                      ops: VisionFileOps) -> VisionEntry? {
        let directory: URL = prepared.store.directory
        let main: String = SaveSlot.mainFileName
        switch ops.probe(VisionSlotRules.url(main, in: directory)) {
        case .absent:
            return VisionEntry.absent
        case .file(let data):
            if let save = VisionSlotRules.checkedSave(data), VisionSlotRules.isEligibleLevel(save) {
                guard let copy = VisionPublish.preserve(data, live: main, in: directory, now: now, ops: ops) else {
                    return nil
                }
                prepared.archivedLive.append(copy)
                return VisionEntry.file(data)
            }
            guard let name = VisionPublish.move(main, prefix: VisionSlotNames.parkedPrefix, expected: data,
                                                in: directory, now: now, ops: ops) else { return nil }
            prepared.parkedLive.append(name)
            return VisionEntry.absent
        case .unsafe:
            guard let name = VisionPublish.move(main, prefix: VisionSlotNames.parkedPrefix, expected: nil,
                                                in: directory, now: now, ops: ops) else { return nil }
            prepared.parkedLive.append(name)
            return VisionEntry.absent
        }
    }

    /// One preset slot (§3.1.3 (1), (4)): an eligible save of an available stream stays and is preserved; an unsafe
    /// or ineligible entry, and every entry while the stream is unavailable, is parked by exclusive rename. The
    /// entry left in the slot, nil when preservation failed.
    private static func preflightPreset(_ preset: Preset, facts: VisionStreamFacts, history: HistoryLog,
                                        prepared: inout VisionPreparedStore, now: Date,
                                        ops: VisionFileOps) -> VisionEntry? {
        let directory: URL = prepared.store.directory
        let live: String = VisionSlotNames.presetFileName(preset)
        switch ops.probe(VisionSlotRules.url(live, in: directory)) {
        case .absent:
            return VisionEntry.absent
        case .file(let data):
            if !prepared.blockedPresets.contains(preset), let save = VisionSlotRules.checkedSave(data),
               VisionSlotRules.isEligibleStreamSave(save, preset: preset, live: live, facts: facts, history: history) {
                guard let copy = VisionPublish.preserve(data, live: live, in: directory, now: now, ops: ops) else {
                    return nil
                }
                prepared.archivedLive.append(copy)
                return VisionEntry.file(data)
            }
            guard let name = VisionPublish.move(live, prefix: VisionSlotNames.parkedPrefix, expected: data,
                                                in: directory, now: now, ops: ops) else { return nil }
            prepared.parkedLive.append(name)
            return VisionEntry.absent
        case .unsafe:
            guard let name = VisionPublish.move(live, prefix: VisionSlotNames.parkedPrefix, expected: nil,
                                                in: directory, now: now, ops: ops) else { return nil }
            prepared.parkedLive.append(name)
            return VisionEntry.absent
        }
    }

    /// The distinct eligible saves among the parked copies of `preset`'s slot (any `parked-slot-*` name ending in
    /// the exact slot file name, the earlier timestamp format included).
    private static func eligibleCandidates(_ preset: Preset, facts: VisionStreamFacts, history: HistoryLog,
                                           directory: URL, ops: VisionFileOps) -> [Data] {
        let live: String = VisionSlotNames.presetFileName(preset)
        var found: [Data] = []
        for name in VisionSlotRules.directoryNames(directory)
        where name.hasPrefix(VisionSlotNames.parkedPrefix) && name.hasSuffix("-" + live) {
            guard case .file(let data) = ops.probe(VisionSlotRules.url(name, in: directory)),
                  let save = VisionSlotRules.checkedSave(data),
                  VisionSlotRules.isEligibleStreamSave(save, preset: preset, live: live, facts: facts,
                                                       history: history) else { continue }
            if !found.contains(data) {
                found.append(data)
            }
        }
        return found
    }

    private static func fallback(_ prepared: VisionPreparedStore, reason: String) -> VisionPreparedStore {
        NSLog("VisionStorage: %@; this session uses a temporary store and leaves the saved games untouched", reason)
        var result: VisionPreparedStore = prepared
        result.store = FileStore.temporary()
        result.isFallback = true
        result.fallbackReason = reason
        // A fresh temporary directory: no holds, no progress, no Infinite stream to offer.
        result.isFreshDirectory = true
        result.migrationIncomplete = false
        result.pendingHolds = []
        result.progressState = VisionProgressDisk.absent
        result.blockedPresets = Set(Preset.allCases)
        return result
    }

    /// §7.4 rule 1: the Vision cut has no mode switch; a stored `lastMode` other than classic (data inherited from
    /// the iPad build) is set to classic in the local store.
    static func pinClassic(_ app: AppModel) {
        if app.settings.lastMode != GameMode.classic || app.selectedMode != GameMode.classic {
            app.selectMode(GameMode.classic)
        }
    }

    /// The app's model on `store` and the guard of its prepared store (S1a): the store is prepared first
    /// (`prepareStore`), the owned live names are protected (after the shared initializer in a fresh directory, so
    /// UI-test fixtures can seed it), then the shared `AppModel` opens the prepared store, the guard records what
    /// it seeded, and the mode is pinned to classic. Production and every test that drives a persistent Vision
    /// session use this pair.
    static func makeLaunch(config: UITestConfig, files store: FileStore, now: Date = Date(),
                           move: (URL, URL) throws -> Void = VisionStorage.moveItem,
                           ops: VisionFileOps = VisionFileOps.standard) -> VisionLaunch {
        let prepared: VisionPreparedStore = prepareStore(store, now: now, move: move, ops: ops)
        let slots: VisionSlotGuard = VisionSlotGuard(prepared: prepared, ops: ops)
        if !prepared.isFreshDirectory {
            slots.protectOwnedNames()
        }
        let app: AppModel = AppModel(config: config, files: prepared.store)
        slots.didOpen(app: app)
        pinClassic(app)
        return VisionLaunch(app: app, storage: slots)
    }

    /// `makeLaunch` without its guard, for hosted tests that only read the model.
    static func makeAppModel(config: UITestConfig, files store: FileStore) -> AppModel {
        return makeLaunch(config: config, files: store).app
    }

    /// The launch of the app: the standard `Application Support/Sudoku/`, or a fresh temporary directory for a
    /// `-uitest*` launch and whenever the app is only hosting unit tests.
    static func makeLaunch() -> VisionLaunch {
        let config: UITestConfig = launchConfig()
        let store: FileStore = config.isUITest ? FileStore.temporary() : FileStore.standard()
        return makeLaunch(config: config, files: store)
    }

    /// Launch arguments as on iOS (`UITestConfig`). Under XCTest the store is always hermetic.
    static func launchConfig() -> UITestConfig {
        if isHostingTests {
            return VisionProbe.hermeticConfig()
        }
        return UITestConfig.fromProcess()
    }

    /// The app was launched by XCTest as the host of `SudokuVisionTests`.
    nonisolated static var isHostingTests: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return true
        }
        return NSClassFromString("XCTestCase") != nil
    }
}

/// What `VisionStorage.parkKillerLevelSlot` or `VisionStorage.parkLegacyRandomLevelSlot` did.
enum VisionParkOutcome: Equatable {
    /// No file, or a file the function does not park (for the killer step: a classic save or a file whose mode
    /// cannot be read).
    case nothingToPark
    /// The save now has this file name.
    case parked(String)
    /// The save that had to be parked is still in the level slot.
    case failed
}

/// The outcome of `VisionStorage.prepareStore`: the store the shared model may open, and what was done.
struct VisionPreparedStore {
    /// The store to open: the one given, or a temporary one when `isFallback`.
    var store: FileStore
    /// The given directory could not be made safe and is not opened in this session.
    var isFallback: Bool = false
    /// Why the directory was not opened (logged).
    var fallbackReason: String? = nil
    /// Name of the parked killer level save, if one was parked.
    var parkedLevelSave: String? = nil
    /// Name of the parked legacy random save, if one was parked.
    var parkedLegacySave: String? = nil
    /// Excluded infinite slot files protected in place through `FileStore.protectedNames`.
    var protectedSlots: [String] = []
    /// Excluded infinite slot files parked by rename (their new names).
    var parkedSlots: [String] = []
    /// The directory had no entry at all: the shared initializer may seed it (UI-test fixtures) before the owned
    /// names are protected.
    var isFreshDirectory: Bool = false
    /// The v0.1 migration is incomplete: no persistent level attachment, no preset stream, no reconciliation.
    var migrationIncomplete: Bool = false
    /// The last verified `progress.json`.
    var progressState: VisionProgressDisk = VisionProgressDisk.absent
    /// Live entries parked by this preflight (their new names).
    var parkedLive: [String] = []
    /// Verified copies of the live saves kept in place (created or reused).
    var archivedLive: [String] = []
    /// Live preset names restored from a parked candidate.
    var restored: [String] = []
    /// Preset streams unavailable for this launch.
    var blockedPresets: Set<Preset> = []
    /// Holds still pending after launch reconciliation (the outcome gate starts closed).
    var pendingHolds: [String] = []
    var reconciliation: VisionReconciliation = VisionReconciliation()

    init(store: FileStore) {
        self.store = store
    }
}

/// The app's model and the guard of the store it opened (`VisionStorage.makeLaunch`).
struct VisionLaunch {
    let app: AppModel
    let storage: VisionSlotGuard
}

/// Vision-only debug launch arguments, used by the CI board screenshots (`.github/workflows/vision.yml`):
/// - `-vision-ring auto|corner|<0...80>`: after the game loads, select a cell and open the digit ring on it
///   (`VisionRingRules.debugRingCell`). Honoured only in a `-uitest*` launch (hermetic store).
/// - `-vision-window open`: the hub opens the board with `openWindow` + `dismissWindow`, the plan's fallback for
///   `pushWindow` (V4), instead of `pushWindow`.
/// - `-vision-complete 1`: after the game loads, every editable cell that does not hold its solution digit is
///   filled through the shared `GameModel` (`select` + `input`, entry mode), so the game finishes the normal way and
///   the board shows its completion card (the victory screenshot, on `classic-almost`). Honoured only in a
///   `-uitest*` launch, like `-vision-ring`; any value other than `1` is off.
/// - `-vision-hub infinite` (S1b): the hub enters the Infinite picker once, on its first appearance (the CI picker
///   screenshots).
/// - `-vision-lesson <id>[:<card>]` (S3, learn-infinite plan §3.2.4): the Learn window opens on that lesson card the
///   first time it appears (the CI lesson screenshots). Parsed here, validated against the shipped groups and the
///   lesson's deck by `VisionLearnCatalog.link(selector:groups:)`; an invalid selector shows the list.
/// - `-vision-learn-return 1` (S3): the one-shot in-app Learn-to-hub return probe, honoured only together with
///   `-uitest-tab learn` (`VisionSessionStore.beginLearnReturnProbe`).
///
/// S1b (learn-infinite plan §5): every one of these is a UI-test hook. `fromProcess()` validates the parsed options
/// against the launch (`validated(isUITest:)`) before the session store or the hub sees them, so a bare
/// `-vision-window open` (or any other `-vision-*` argument) on a real-store launch changes nothing.
struct VisionLaunchOptions: Equatable {
    var ring: VisionRingRequest? = nil
    var opensBoardWithOpenWindow: Bool = false
    var completesAtLoad: Bool = false
    /// `-vision-hub infinite`: the hub page the first hub appearance enters.
    var hubPage: VisionHubPage? = nil
    /// `-vision-lesson <id>[:<card>]` (S3): the lesson card the Learn window opens on, once; not yet validated.
    var lesson: VisionLessonSelector? = nil
    /// `-vision-learn-return 1` (S3): run the one-shot Learn-to-hub return probe.
    var learnReturn: Bool = false
    /// `-vision-explain-lesson 1` (S6): the first valid load of the launch fixture's 讲解 (`-uitest-explain`) opens the
    /// lesson sheet of its card, once, when that card has a lesson.
    var explainLesson: Bool = false

    init() {}

    init(arguments args: [String]) {
        if let value = VisionLaunchOptions.value(after: "-vision-ring", in: args) {
            if value == "corner" {
                ring = VisionRingRequest.corner
            } else if let cell = Int(value), cell >= 0, cell < 81 {
                ring = VisionRingRequest.cell(cell)
            } else {
                ring = VisionRingRequest.selected
            }
        }
        if let value = VisionLaunchOptions.value(after: "-vision-window", in: args) {
            opensBoardWithOpenWindow = value == "open"
        }
        if let value = VisionLaunchOptions.value(after: "-vision-complete", in: args) {
            completesAtLoad = value == "1"
        }
        if let value = VisionLaunchOptions.value(after: "-vision-hub", in: args) {
            hubPage = VisionHubPage(rawValue: value)
        }
        if let value = VisionLaunchOptions.value(after: "-vision-lesson", in: args) {
            lesson = VisionLessonSelector(value)
        }
        if let value = VisionLaunchOptions.value(after: "-vision-learn-return", in: args) {
            learnReturn = value == "1"
        }
        if let value = VisionLaunchOptions.value(after: "-vision-explain-lesson", in: args) {
            explainLesson = value == "1"
        }
    }

    /// The options a launch may use: all of them in a UI-test launch (hermetic store), none otherwise.
    func validated(isUITest: Bool) -> VisionLaunchOptions {
        return isUITest ? self : VisionLaunchOptions()
    }

    /// The options of `args`, validated against the same arguments' UI-test flag (`UITestConfig.isUITest`: some
    /// argument starts with `-uitest`).
    static func launch(arguments args: [String]) -> VisionLaunchOptions {
        return VisionLaunchOptions(arguments: args).validated(isUITest: UITestConfig(arguments: args).isUITest)
    }

    /// The process's options, validated against the configuration the store was chosen with
    /// (`VisionStorage.launchConfig`: a `-uitest*` launch, or the app hosting unit tests).
    @MainActor
    static func fromProcess() -> VisionLaunchOptions {
        let parsed: VisionLaunchOptions = VisionLaunchOptions(arguments: ProcessInfo.processInfo.arguments)
        return parsed.validated(isUITest: VisionStorage.launchConfig().isUITest)
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// A hub page a UI-test launch may enter at its first hub appearance (`-vision-hub`).
enum VisionHubPage: String, Equatable {
    /// The Infinite picker.
    case infinite
}

/// The value of `-vision-lesson <id>[:<card>]` (S3), as written: a lesson identifier and a card index (0 when the
/// card is left out). Only the syntax is checked here; `VisionLearnCatalog.link(selector:groups:)` decides whether it
/// names a shown card.
struct VisionLessonSelector: Equatable {
    let id: String
    let card: Int

    init(id: String, card: Int) {
        self.id = id
        self.card = card
    }

    /// nil for an empty identifier, more than one `:` or a card that is not an integer.
    init?(_ text: String) {
        let parts: [Substring] = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2, let name = parts.first, !name.isEmpty else { return nil }
        var index: Int = 0
        if parts.count == 2 {
            guard let parsed = Int(parts[1]) else { return nil }
            index = parsed
        }
        id = String(name)
        card = index
    }
}
