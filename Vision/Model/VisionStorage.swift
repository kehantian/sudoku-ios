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

    /// Parks every infinite slot file by rename (used only when `FileStore.protectedNames` cannot protect them,
    /// see `prepareStore`). Returns the parked names, nil as soon as one move fails (files parked before it stay
    /// parked; the others are where they were).
    nonisolated static func parkInfiniteSlots(in directory: URL, now: Date = Date(),
                                              move: (URL, URL) throws -> Void = VisionStorage.moveItem) -> [String]? {
        var parked: [String] = []
        let stem: String = parkedSlotPrefix + String(Int(now.timeIntervalSince1970))
        for name in infiniteSlotFiles(in: directory) {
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

    /// Everything that must happen to a store before the shared `AppModel` opens it (§7.4 rule 2), in this order:
    ///
    /// 1. A killer game in the level slot is parked by rename. If it cannot be parked, the directory is not opened
    ///    at all: the shared model would read the killer game as the current one and classic play would overwrite
    ///    it and record it as abandoned.
    ///    A legacy v0.1 random game in the level slot is parked by rename in the same way and with the same failure
    ///    rule (`parkLegacyRandomLevelSlot`): left in the slot it would leave the hub with nothing to play. It is
    ///    parked before the migration, so a failed park leaves the directory byte for byte; the parked file is the
    ///    untouched original, which is what the migration's backup copy would have been.
    ///
    ///    After this step the level slot holds a classic level or nothing the shared model keeps: every other file
    ///    there (unreadable, or a save whose slot is not the level slot) is dropped from the slot by the shared
    ///    scan (renamed to `.unreadable` where the shared rule renames; an empty or protected file only leaves
    ///    memory) and the slot is free. So a classic level can always be started or resumed.
    /// 2. The shared v0.1 migration runs here first (`StoreMigration.migrate`, idempotent; `AppModel.init` runs it
    ///    again and then finds it done).
    /// 3. The infinite slot files of both modes are shielded from the shared launch scan, which deletes a stale
    ///    one and renames an unreadable one before any mode filter runs:
    ///    - migration complete: their names go into `FileStore.protectedNames`, which makes the shared store's
    ///      write, delete, rename and quarantine of them no-ops. The files keep their names.
    ///    - migration incomplete: `AppModel.init` replaces `protectedNames` with the legacy file names, so the
    ///      protection would be lost. The files are parked by rename instead. If one cannot be parked, the
    ///      directory is not opened.
    ///
    /// "Not opened" means the session runs on a fresh temporary store (`isFallback`): the game is playable, nothing
    /// in the real directory is read, written, renamed or deleted by the shared model, and nothing of the session
    /// is kept. The next launch tries again.
    static func prepareStore(_ store: FileStore, now: Date = Date(),
                             move: (URL, URL) throws -> Void = VisionStorage.moveItem) -> VisionPreparedStore {
        let directory: URL = store.directory
        var prepared: VisionPreparedStore = VisionPreparedStore(store: store)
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
        let slots: [String] = infiniteSlotFiles(in: directory)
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

    private static func fallback(_ prepared: VisionPreparedStore, reason: String) -> VisionPreparedStore {
        NSLog("VisionStorage: %@; this session uses a temporary store and leaves the saved games untouched", reason)
        var result: VisionPreparedStore = prepared
        result.store = FileStore.temporary()
        result.isFallback = true
        return result
    }

    /// §7.4 rule 1: the Vision cut has no mode switch; a stored `lastMode` other than classic (data inherited from
    /// the iPad build) is set to classic in the local store.
    static func pinClassic(_ app: AppModel) {
        if app.settings.lastMode != GameMode.classic || app.selectedMode != GameMode.classic {
            app.selectMode(GameMode.classic)
        }
    }

    /// The app's model on `store`: the store is prepared first (`prepareStore`), then the shared `AppModel` opens
    /// the prepared store, then the mode is pinned to classic.
    static func makeAppModel(config: UITestConfig, files store: FileStore) -> AppModel {
        let prepared: VisionPreparedStore = prepareStore(store)
        let app: AppModel = AppModel(config: config, files: prepared.store)
        pinClassic(app)
        return app
    }

    /// The store of this launch: the standard `Application Support/Sudoku/`, or a fresh temporary directory for a
    /// `-uitest*` launch and whenever the app is only hosting unit tests.
    static func makeAppModel() -> AppModel {
        let config: UITestConfig = launchConfig()
        let store: FileStore = config.isUITest ? FileStore.temporary() : FileStore.standard()
        return makeAppModel(config: config, files: store)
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
    /// Name of the parked killer level save, if one was parked.
    var parkedLevelSave: String? = nil
    /// Name of the parked legacy random save, if one was parked.
    var parkedLegacySave: String? = nil
    /// Infinite slot files protected in place through `FileStore.protectedNames`.
    var protectedSlots: [String] = []
    /// Infinite slot files parked by rename (their new names).
    var parkedSlots: [String] = []

    init(store: FileStore) {
        self.store = store
    }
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
struct VisionLaunchOptions: Equatable {
    var ring: VisionRingRequest? = nil
    var opensBoardWithOpenWindow: Bool = false
    var completesAtLoad: Bool = false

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
    }

    static func fromProcess() -> VisionLaunchOptions {
        return VisionLaunchOptions(arguments: ProcessInfo.processInfo.arguments)
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
