import Foundation
import Observation
import SwiftUI
import SudokuCore

/// JSON files in `Application Support/Sudoku/` (or a fresh temporary directory for UI tests).
final class FileStore {
    let directory: URL
    /// File names that must not be written, deleted or renamed in this session (fix-review M3): the legacy v0.1 files
    /// while their migration backup is incomplete. Writes to them fail (return false) and are logged.
    var protectedNames: Set<String> = []
    /// Successful writes per file name in this session (tests: which action wrote a file; APP-18 review N5).
    private(set) var writeCounts: [String: Int] = [:]
    /// Sticky for the session (Y2 redesign K20 / S8, review-2 note 4): set by the first failed write or delete of any
    /// file, and by a store whose value could not be encoded (`noteWriteFailure`). A session with a failed write does
    /// not sync; it is never cleared by a later successful write.
    private(set) var sessionWriteFailed: Bool = false
    /// Tests only: when true, every successful write, delete and backup is appended to `operationLog`
    /// ("write <name>", "delete <name>", "backup <subdirectory>/<name>"), so a test can check their order.
    var logsOperations: Bool = false
    private(set) var operationLog: [String] = []

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func standard() -> FileStore {
        let urls = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        let base: URL = urls.first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return FileStore(directory: base.appendingPathComponent("Sudoku", isDirectory: true))
    }

    /// Hermetic storage for UI tests.
    static func temporary() -> FileStore {
        let name = "uitest-" + UUID().uuidString
        let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent(name, isDirectory: true)
        return FileStore(directory: url)
    }

    func url(_ name: String) -> URL {
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    func read(_ name: String) -> Data? {
        return try? Data(contentsOf: url(name))
    }

    /// Returns false when the file could not be written (fix-review H2: callers keep a save until the outcome that
    /// retires it is on disk).
    @discardableResult
    func write(_ data: Data, to name: String) -> Bool {
        if isProtected(name) {
            noteWriteFailure()
            return false
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try data.write(to: url(name), options: .atomic)
            writeCounts[name, default: 0] += 1
            log("write " + name)
            return true
        } catch {
            noteWriteFailure()
            return false
        }
    }

    /// Removes `name`. Returns true when the file is gone afterwards (an absent file counts as deleted); false (and
    /// `sessionWriteFailed`) when it is protected or could not be removed (review-2 note 4).
    @discardableResult
    func delete(_ name: String) -> Bool {
        if isProtected(name) {
            noteWriteFailure()
            return false
        }
        let target: URL = url(name)
        if !FileManager.default.fileExists(atPath: target.path) { return true }
        do {
            try FileManager.default.removeItem(at: target)
        } catch {
            if FileManager.default.fileExists(atPath: target.path) {
                noteWriteFailure()
                return false
            }
        }
        log("delete " + name)
        return true
    }

    /// Latches `sessionWriteFailed` (a store whose value could not be encoded calls this too).
    func noteWriteFailure() {
        if !sessionWriteFailed {
            sessionWriteFailed = true
            NSLog("FileStore: a write or delete failed; sync stays off for this session")
        }
    }

    private func log(_ entry: String) {
        if logsOperations {
            operationLog.append(entry)
        }
    }

    /// True (and logged) for a name in `protectedNames`.
    private func isProtected(_ name: String) -> Bool {
        guard protectedNames.contains(name) else { return false }
        NSLog("FileStore: %@ is kept untouched until its migration backup succeeds", name)
        return true
    }

    func exists(_ name: String) -> Bool {
        return FileManager.default.fileExists(atPath: url(name).path)
    }

    /// File names in the directory (no subdirectory contents); [] if it cannot be listed.
    func list() -> [String] {
        let names: [String]? = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        return names ?? []
    }

    func modificationDate(_ name: String) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url(name).path) else { return nil }
        return attributes[FileAttributeKey.modificationDate] as? Date
    }

    /// Where sync keeps a save file it replaces or retires, and where a stale slot is moved (Y2 redesign S4, Q5, Q6):
    /// one file per slot, the newest wins, never cleaned up.
    static let syncReplacedDirectory: String = "sync-replaced"

    /// Copies `name` to `<directory>/<subdirectory>/<name>`, replacing an earlier copy there, and returns true only
    /// when the copy on disk then holds exactly the bytes of `name` (Y2 redesign §11 Y3a, S4). The file is copied to
    /// a temporary name in the same folder first and only then swapped in, so an earlier copy is never removed before
    /// the new one is complete: on any failure the earlier copy stays as it was. False when `name` does not exist.
    @discardableResult
    func backUp(_ name: String, toSubdirectory subdirectory: String) -> Bool {
        return backUp(name, toSubdirectory: subdirectory, as: name)
    }

    /// `backUp`, keeping every earlier copy: when `<subdirectory>/<name>` already holds other bytes, the copy goes
    /// to the first free `<stem>-2.json`, `<stem>-3.json`, … An identical copy already there counts as done. Used for
    /// the history backup before a file with unreadable records is first rewritten.
    @discardableResult
    func preserve(_ name: String, inSubdirectory subdirectory: String) -> Bool {
        guard let source = read(name) else { return false }
        let folder: URL = directory.appendingPathComponent(subdirectory, isDirectory: true)
        let stem: String = (name as NSString).deletingPathExtension
        let ext: String = (name as NSString).pathExtension
        var candidate: String = name
        var n = 1
        while true {
            let target: URL = folder.appendingPathComponent(candidate, isDirectory: false)
            guard FileManager.default.fileExists(atPath: target.path) else { break }
            if let existing = try? Data(contentsOf: target), existing == source { return true }
            n += 1
            candidate = ext.isEmpty ? stem + "-" + String(n) : stem + "-" + String(n) + "." + ext
        }
        return backUp(name, toSubdirectory: subdirectory, as: candidate)
    }

    private func backUp(_ name: String, toSubdirectory subdirectory: String, as targetName: String) -> Bool {
        let fm = FileManager.default
        guard let source = read(name) else { return false }
        let folder: URL = directory.appendingPathComponent(subdirectory, isDirectory: true)
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: folder.path, isDirectory: &isDirectory) {
            if !isDirectory.boolValue { return false }
        } else {
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                return false
            }
        }
        let target: URL = folder.appendingPathComponent(targetName, isDirectory: false)
        let temporary: URL = folder.appendingPathComponent("." + targetName + "." + UUID().uuidString + ".tmp",
                                                           isDirectory: false)
        do {
            try source.write(to: temporary)
        } catch {
            try? fm.removeItem(at: temporary)
            return false
        }
        // rename(2) swaps the complete copy in atomically: the earlier copy stays until it is replaced.
        guard fileStoreAtomicReplace(temporary, with: target) else {
            try? fm.removeItem(at: temporary)
            return false
        }
        guard let copied = try? Data(contentsOf: target), copied == source else { return false }
        log("backup " + subdirectory + "/" + targetName)
        return true
    }

    /// Renames `name` to `newName`, replacing an existing `newName`.
    func rename(_ name: String, to newName: String) {
        if isProtected(name) || isProtected(newName) { return }
        let target = url(newName)
        if FileManager.default.fileExists(atPath: target.path) {
            try? FileManager.default.removeItem(at: target)
        }
        try? FileManager.default.moveItem(at: url(name), to: target)
    }

    /// Rule 5 of PLAN-v2 §8.2: a file that exists, is non-empty and failed to decode is renamed to
    /// `<name>.unreadable` before its store starts with defaults (so it is never overwritten).
    /// Returns true when nothing unread is left under `name`: the file was moved, or it is absent or empty. False when
    /// a non-empty file is still in place (protected, or the rename failed): the caller then treats that document as
    /// unreadable for sync (Y2 redesign S3).
    @discardableResult
    func quarantine(_ name: String) -> Bool {
        if !isProtected(name) && StoreMigration.quarantine(name, in: directory) {
            return true
        }
        return isAbsentOrEmpty(name)
    }

    /// True when `name` does not exist or is an empty file.
    func isAbsentOrEmpty(_ name: String) -> Bool {
        if !exists(name) { return true }
        guard let data = read(name) else { return false }
        return data.isEmpty
    }

    func readJSON<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = read(name) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    @discardableResult
    func writeJSON<T: Encodable>(_ value: T, to name: String) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return false }
        return write(data, to: name)
    }
}

/// POSIX `rename(2)` of `source` onto `target` (same folder): replaces `target` atomically. At file scope so that
/// `rename` is the C function, not `FileStore.rename(_:to:)`.
private func fileStoreAtomicReplace(_ source: URL, with target: URL) -> Bool {
    return source.withUnsafeFileSystemRepresentation { (from: UnsafePointer<CChar>?) -> Bool in
        target.withUnsafeFileSystemRepresentation { (to: UnsafePointer<CChar>?) -> Bool in
            guard let from = from, let to = to else { return false }
            return rename(from, to) == 0
        }
    }
}

@MainActor
@Observable
final class ProgressStore {
    private static let fileName = "progress.json"

    /// Level records (Core `LevelProgress`, persisted as the bare v0.1 dictionary).
    private(set) var progress: LevelProgress
    /// False when the last write of `progress.json` failed (fix-review H2).
    @ObservationIgnored private(set) var lastWriteSucceeded: Bool = true
    /// Y2 redesign S3: false for the whole session when a non-empty `progress.json` could neither be read nor
    /// quarantined (its content is still on disk, unread): sync neither overwrites nor uploads it.
    @ObservationIgnored private(set) var isFullyRead: Bool = true
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        let loaded: (progress: LevelProgress, fullyRead: Bool) = ProgressStore.load(files: files)
        self.progress = loaded.progress
        self.isFullyRead = loaded.fullyRead
    }

    private static func load(files: FileStore) -> (progress: LevelProgress, fullyRead: Bool) {
        guard let data = files.read(ProgressStore.fileName) else {
            return (progress: LevelProgress(), fullyRead: files.isAbsentOrEmpty(ProgressStore.fileName))
        }
        if let loaded = LevelProgress.decode(data) {
            return (progress: loaded, fullyRead: true)
        }
        let moved: Bool = files.quarantine(ProgressStore.fileName)
        return (progress: LevelProgress(), fullyRead: moved)
    }

    /// Sync (Y2 redesign §11 Y3a): replaces the records with `merged` (a join of these records and the server's) and
    /// writes the file. Returns false when the write failed.
    @discardableResult
    func apply(merged: LevelProgress) -> Bool {
        progress = merged
        save()
        return lastWriteSucceeded
    }

    var records: [String: LevelRecord] {
        return progress.records
    }

    static func key(mode: GameMode, preset: Preset, level: Int) -> String {
        return LevelProgress.key(mode: mode, preset: preset, level: level)
    }

    func record(mode: GameMode, preset: Preset, level: Int) -> LevelRecord? {
        return progress.record(mode: mode, preset: preset, level: level)
    }

    func completedCount(mode: GameMode, preset: Preset) -> Int {
        return progress.completedCount(mode: mode, preset: preset)
    }

    /// Completed levels over every mode and preset.
    func totalCompleted() -> Int {
        return progress.totalCompleted()
    }

    /// Lowest level that is not completed yet, nil if every level is done.
    func nextLevel(mode: GameMode, preset: Preset) -> Int? {
        return progress.nextLevel(mode: mode, preset: preset)
    }

    func fastestSeconds(mode: GameMode, preset: Preset) -> Int? {
        return progress.fastestSeconds(mode: mode, preset: preset)
    }

    func sumBestSeconds(mode: GameMode, preset: Preset) -> Int {
        return progress.sumBestSeconds(mode: mode, preset: preset)
    }

    /// A level game was started ("played").
    func markPlayed(mode: GameMode, preset: Preset, level: Int) {
        var updated: LevelProgress = progress
        if updated.markPlayed(mode: mode, preset: preset, level: level) {
            progress = updated
            save()
        }
    }

    /// Returns true for the first completion or a new best time.
    @discardableResult
    func markCompleted(mode: GameMode, preset: Preset, level: Int, seconds: Int, hints: Int) -> Bool {
        var updated: LevelProgress = progress
        let isNewBest: Bool = updated.markCompleted(mode: mode, preset: preset, level: level, seconds: seconds, hints: hints)
        progress = updated
        save()
        return isNewBest
    }

    /// `-uitest-progress 1`: classic/easy 1-7 completed (185...431 s), level 8 played; killer/easy 1-2 completed.
    func seedForUITests() {
        var seeded: [String: LevelRecord] = [:]
        for level in 1...7 {
            let seconds = 185 + (level - 1) * 41
            seeded[ProgressStore.key(mode: .classic, preset: .easy, level: level)] =
                LevelRecord(completed: true, bestSeconds: seconds, hints: level % 3 == 0 ? 1 : 0)
        }
        seeded[ProgressStore.key(mode: .classic, preset: .easy, level: 8)] =
            LevelRecord(completed: false, bestSeconds: 0, hints: 0)
        seeded[ProgressStore.key(mode: .killer, preset: .easy, level: 1)] =
            LevelRecord(completed: true, bestSeconds: 512, hints: 0)
        seeded[ProgressStore.key(mode: .killer, preset: .easy, level: 2)] =
            LevelRecord(completed: true, bestSeconds: 689, hints: 1)
        progress = LevelProgress(records: seeded)
        save()
    }

    /// `-uitest-progress far` (polish P4, A8): classic/easy 1-140 completed, so the next level, 141, lies far down the
    /// list.
    func seedFarForUITests() {
        var seeded: [String: LevelRecord] = [:]
        for level in 1...140 {
            let seconds: Int = 185 + (level * 37) % 300
            seeded[ProgressStore.key(mode: .classic, preset: .easy, level: level)] =
                LevelRecord(completed: true, bestSeconds: seconds, hints: 0)
        }
        progress = LevelProgress(records: seeded)
        save()
    }

    private func save() {
        guard let data = progress.encoded() else {
            lastWriteSucceeded = false
            files.noteWriteFailure()
            return
        }
        lastWriteSucceeded = files.write(data, to: ProgressStore.fileName)
    }
}

@MainActor
@Observable
final class SettingsStore {
    private static let fileName = "settings.json"

    /// Core `SettingsData` (v0.1 files decode field by field, new fields take their defaults).
    private(set) var data: SettingsData
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        self.data = SettingsStore.load(files: files)
    }

    private static func load(files: FileStore) -> SettingsData {
        var loaded: SettingsData = SettingsData.defaults
        if let raw = files.read(SettingsStore.fileName) {
            if let decoded = SettingsData.decode(raw) {
                loaded = decoded
            } else {
                files.quarantine(SettingsStore.fileName)
            }
        }
        // Decoded custom values are not clamped automatically.
        loaded.classicCustom = loaded.classicCustom.clamped
        loaded.killerCustom = loaded.killerCustom.clamped
        loaded.minefieldCustom = loaded.minefieldCustom.clamped
        loaded.schemaVersion = SettingsData.currentVersion
        return loaded
    }

    var highlightErrors: Bool { return data.highlightErrors }
    var lastMode: GameMode { return data.lastMode }
    var classicCustom: ClassicCustom { return data.classicCustom }
    var killerCustom: KillerCustom { return data.killerCustom }
    /// Minefield custom values (M5b: stored and clamped; M6: the custom sheet reads and writes them).
    var minefieldCustom: MinefieldCustom { return data.minefieldCustom }
    var showTimer: Bool { return data.showTimer }
    var haptics: Bool { return data.haptics }
    var appearance: AppearanceSetting { return data.appearance }
    /// 自动提示 (APP-18): the idle hint on the game screen.
    var idleHint: Bool { return data.idleHint }
    /// 「iCloud 同步」 (sync plan B5, K4): this device syncs. Change it through `AppModel.setSyncEnabled`, which also
    /// starts or stops the sync coordinator.
    var iCloudSync: Bool { return data.iCloudSync }

    /// The scheme to force, or nil to follow the system.
    var colorScheme: ColorScheme? {
        switch data.appearance {
        case .system:
            return nil
        case .light:
            return ColorScheme.light
        case .dark:
            return ColorScheme.dark
        }
    }

    func setHighlightErrors(_ value: Bool) {
        if data.highlightErrors == value { return }
        data.highlightErrors = value
        save()
    }

    func setLastMode(_ mode: GameMode) {
        if data.lastMode == mode { return }
        data.lastMode = mode
        save()
    }

    /// `minefield` nil keeps the stored minefield values (callers from before M6).
    func setCustom(classic: ClassicCustom, killer: KillerCustom, minefield: MinefieldCustom? = nil) {
        data.classicCustom = classic.clamped
        data.killerCustom = killer.clamped
        if let mine = minefield {
            data.minefieldCustom = mine.clamped
        }
        save()
    }

    func setShowTimer(_ value: Bool) {
        if data.showTimer == value { return }
        data.showTimer = value
        save()
    }

    func setHaptics(_ value: Bool) {
        if data.haptics == value { return }
        data.haptics = value
        save()
    }

    func setIdleHint(_ value: Bool) {
        if data.idleHint == value { return }
        data.idleHint = value
        save()
    }

    /// Only `AppModel.setSyncEnabled` and `SyncCoordinator` (a halt turns sync off, B4) call this.
    func setICloudSync(_ value: Bool) {
        if data.iCloudSync == value { return }
        data.iCloudSync = value
        save()
    }

    func setAppearance(_ value: AppearanceSetting) {
        if data.appearance == value { return }
        data.appearance = value
        save()
    }

    /// `-uitest-errors off` (hermetic store; written like any other change).
    func setErrorsForUITests(_ value: Bool) {
        setHighlightErrors(value)
    }

    private func save() {
        guard let encoded = data.encoded() else { return }
        files.write(encoded, to: SettingsStore.fileName)
    }
}

/// Progress of the infinite streams (`infinite.json`): stats per bucket, cursor per stream.
@MainActor
@Observable
final class InfiniteStore {
    private static let fileName = "infinite.json"

    private(set) var progress: InfiniteProgress
    /// False when the last write of `infinite.json` failed (fix-review H2): the in-memory cursor is then ahead of the
    /// file, so a save below it is only hidden, never deleted, in this session.
    @ObservationIgnored private(set) var lastWriteSucceeded: Bool = true
    /// Y2 redesign S3: a non-empty `infinite.json` that could neither be read nor quarantined (sticky for the session).
    @ObservationIgnored private var unreadFileLeft: Bool = false
    /// Y2 redesign S3, risk 8: `infinite.json` was decoded only in part (the tolerant reader dropped or zeroed
    /// something the strict shape requires). Cleared once this store has written the file.
    @ObservationIgnored private var readInPart: Bool = false
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        let loaded: (progress: InfiniteProgress, unreadFileLeft: Bool, readInPart: Bool) =
            InfiniteStore.load(files: files)
        self.progress = loaded.progress
        self.unreadFileLeft = loaded.unreadFileLeft
        self.readInPart = loaded.readInPart
    }

    /// True when the file on disk was read completely (or is absent, empty or quarantined): sync may merge into it.
    var isFullyRead: Bool {
        return !unreadFileLeft && !readInPart
    }

    /// True when the save of `request` is for an infinite puzzle whose outcome is already committed (fix-review H2).
    func isStale(_ request: GenerationRequest) -> Bool {
        return progress.isStale(request)
    }

    private static func load(files: FileStore)
        -> (progress: InfiniteProgress, unreadFileLeft: Bool, readInPart: Bool) {
        guard let data = files.read(InfiniteStore.fileName) else {
            let left: Bool = !files.isAbsentOrEmpty(InfiniteStore.fileName)
            return (progress: InfiniteProgress(), unreadFileLeft: left, readInPart: false)
        }
        if let loaded = InfiniteProgress.decode(data) {
            return (progress: loaded, unreadFileLeft: false, readInPart: !InfiniteProgress.isFullyDecodable(data))
        }
        let moved: Bool = files.quarantine(InfiniteStore.fileName)
        return (progress: InfiniteProgress(), unreadFileLeft: !moved, readInPart: false)
    }

    /// Sync (Y2 redesign §11 Y3a): replaces the progress with `merged` (a join of this progress and the server's)
    /// and writes the file. Returns false when the write failed.
    @discardableResult
    func apply(merged: InfiniteProgress) -> Bool {
        progress = merged
        save()
        return lastWriteSucceeded
    }

    /// Index of the next puzzle of the stream (>= 1).
    func cursor(mode: GameMode, difficulty: Difficulty) -> Int {
        return progress.cursor(mode: mode, difficulty: difficulty)
    }

    func stats(mode: GameMode, difficulty: Difficulty) -> InfiniteStats {
        return progress.stats(mode: mode, difficulty: difficulty)
    }

    @discardableResult
    func recordCompleted(mode: GameMode, difficulty: Difficulty, index: Int, seconds: Int,
                         assisted: Bool) -> (streak: Int, newBestStreak: Bool, newBestTime: Bool) {
        var updated: InfiniteProgress = progress
        // Review-2 note 2: stamped, so the streak with the later stamp wins a sync merge.
        let result: (streak: Int, newBestStreak: Bool, newBestTime: Bool) =
            updated.recordCompleted(mode: mode, difficulty: difficulty, index: index, seconds: seconds,
                                    assisted: assisted, now: AppModel.nowSeconds())
        progress = updated
        save()
        return result
    }

    func recordSkipped(mode: GameMode, difficulty: Difficulty, index: Int) {
        var updated: InfiniteProgress = progress
        updated.recordSkipped(mode: mode, difficulty: difficulty, index: index, now: AppModel.nowSeconds())
        progress = updated
        save()
    }

    // MARK: - Aggregates for home

    /// Infinite puzzles completed in `mode` (all buckets).
    func completed(mode: GameMode) -> Int {
        var n = 0
        for s in progress.buckets(mode: mode) {
            n += s.completed
        }
        return n
    }

    /// Highest current streak among the buckets of `mode`.
    func bestCurrentStreak(mode: GameMode) -> Int {
        var best = 0
        for s in progress.buckets(mode: mode) {
            best = max(best, s.currentStreak)
        }
        return best
    }

    var totalCompleted: Int {
        var n = 0
        for (_, s) in progress.stats {
            n += s.completed
        }
        return n
    }

    var highestCurrentStreak: Int {
        var best = 0
        for (_, s) in progress.stats {
            best = max(best, s.currentStreak)
        }
        return best
    }

    var bestStreakEver: Int {
        var best = 0
        for (_, s) in progress.stats {
            best = max(best, s.bestStreak)
        }
        return best
    }

    /// `-uitest-infinite 1` (PLAN-v2 §9.2): classic easy 12 done / streak 4 / best 7, classic medium 3 / 1 / 2,
    /// classic custom 5 / 2 / 3, killer easy 2 / 2 / 2; cursors one past the completed count, except classic
    /// medium whose cursor 4 is the in-progress slot seeded by the app model.
    func seedForUITests() {
        var seeded = InfiniteProgress()
        let classicEasy = Difficulty.preset(Preset.easy)
        let classicMedium = Difficulty.preset(Preset.medium)
        let classicCustom = Difficulty.customClassic(ClassicCustom())
        let killerEasy = Difficulty.preset(Preset.easy)
        seeded.stats[InfiniteProgress.bucketKey(mode: .classic, difficulty: classicEasy)] =
            InfiniteStats(completed: 12, currentStreak: 4, bestStreak: 7, bestSeconds: 141, totalSeconds: 12 * 236)
        seeded.stats[InfiniteProgress.bucketKey(mode: .classic, difficulty: classicMedium)] =
            InfiniteStats(completed: 3, currentStreak: 1, bestStreak: 2, bestSeconds: 352, totalSeconds: 3 * 418)
        seeded.stats[InfiniteProgress.bucketKey(mode: .classic, difficulty: classicCustom)] =
            InfiniteStats(completed: 5, currentStreak: 2, bestStreak: 3, bestSeconds: 288, totalSeconds: 5 * 340)
        seeded.stats[InfiniteProgress.bucketKey(mode: .killer, difficulty: killerEasy)] =
            InfiniteStats(completed: 2, currentStreak: 2, bestStreak: 2, bestSeconds: 604, totalSeconds: 2 * 655)
        seeded.cursors[InfiniteProgress.streamKey(mode: .classic, difficulty: classicEasy)] = 13
        seeded.cursors[InfiniteProgress.streamKey(mode: .classic, difficulty: classicMedium)] = 4
        seeded.cursors[InfiniteProgress.streamKey(mode: .classic, difficulty: classicCustom)] = 6
        seeded.cursors[InfiniteProgress.streamKey(mode: .killer, difficulty: killerEasy)] = 3
        progress = seeded
        save()
    }

    private func save() {
        guard let data = progress.encoded() else {
            lastWriteSucceeded = false
            files.noteWriteFailure()
            return
        }
        lastWriteSucceeded = files.write(data, to: InfiniteStore.fileName)
        if lastWriteSucceeded {
            // The file now holds exactly this progress.
            readInPart = false
        }
    }
}

/// History of ended games (`history.json`, PLAN-tabbar §5.2, §5.3): written synchronously, once per ended game.
@MainActor
@Observable
final class HistoryStore {
    private static let fileName = "history.json"
    /// Where a file with unreadable records is copied before its first rewrite.
    private static let backupDirectory = "backup-history"

    private(set) var log: HistoryLog
    /// False when the last write of `history.json` failed or was refused (Y2 redesign S3; the H2 callers use the
    /// result of `append` directly).
    @ObservationIgnored private(set) var lastWriteSucceeded: Bool = true
    /// Y2 redesign S3: a non-empty `history.json` that could neither be read nor quarantined (sticky for the session).
    @ObservationIgnored private var unreadFileLeft: Bool = false
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        let loaded: (log: HistoryLog, unreadFileLeft: Bool) = HistoryStore.load(files: files)
        self.log = loaded.log
        self.unreadFileLeft = loaded.unreadFileLeft
    }

    /// True when every record of the file on disk is in `log` (Y2 redesign S3): false while records the reader had
    /// to skip (`droppedOnDecode`) are still in the file, i.e. until the file was backed up to `backup-history/`
    /// (verified) and rewritten, and for the whole session when a non-empty file could neither be read nor
    /// quarantined.
    var isFullyRead: Bool {
        return !unreadFileLeft && log.droppedOnDecode == 0
    }

    /// Absent = empty. Unreadable or from a newer schema: quarantined, start empty.
    private static func load(files: FileStore) -> (log: HistoryLog, unreadFileLeft: Bool) {
        guard let data = files.read(HistoryStore.fileName) else {
            return (log: HistoryLog(), unreadFileLeft: !files.isAbsentOrEmpty(HistoryStore.fileName))
        }
        if let loaded = HistoryLog.decode(data) {
            return (log: loaded, unreadFileLeft: false)
        }
        let moved: Bool = files.quarantine(HistoryStore.fileName)
        return (log: HistoryLog(), unreadFileLeft: !moved)
    }

    /// Sync (Y2 redesign §11 Y3a): replaces the records with `merged` (`SyncMerge.history` of this log and the
    /// server's, oldest first, `seq` 1…n) and writes the file (after the verified backup when records were skipped on
    /// decode). Returns false when the write failed or was refused.
    @discardableResult
    func apply(merged: [HistoryRecord]) -> Bool {
        log = HistoryLog(records: merged, droppedOnDecode: log.droppedOnDecode)
        return save()
    }

    /// Appends one ended game (seq assigned, oldest trimmed beyond the cap) and writes the file. Returns false when
    /// the file could not be written (fix-review H2).
    @discardableResult
    func append(_ record: HistoryRecord) -> Bool {
        var updated: HistoryLog = log
        updated.append(record)
        log = updated
        return save()
    }

    /// True when the infinite puzzle of `request` already has a record of `outcome` (fix-review H2 dedupe).
    func containsEnded(_ request: GenerationRequest, outcome: HistoryOutcome) -> Bool {
        return log.containsEnded(request, outcome: outcome)
    }

    /// `-uitest-history 1` (PLAN-tabbar §6.1): 8 records, all strictly before today, on the local start of
    /// yesterday, of 3 days ago and of 8 days ago (+ 9...20 h); classic and killer; level / infinite / custom;
    /// one skipped, one abandoned, one with hints and mistakes; none with 754 s (the `classic-almost` fixture).
    func seedForUITests(now: Date, calendar: Calendar) {
        let today: Date = calendar.startOfDay(for: now)
        let yesterday: Date = HistoryStore.dayStart(daysBefore: 1, today: today, calendar: calendar)
        let threeAgo: Date = HistoryStore.dayStart(daysBefore: 3, today: today, calendar: calendar)
        let eightAgo: Date = HistoryStore.dayStart(daysBefore: 8, today: today, calendar: calendar)
        let classicEasy = Difficulty.preset(Preset.easy)
        let classicHard = Difficulty.preset(Preset.hard)
        let medium = Difficulty.preset(Preset.medium)
        let classicCustom = Difficulty.customClassic(ClassicCustom())
        let killerCustom = Difficulty.customKiller(KillerCustom())
        let entries: [HistoryRecord] = [
            HistoryStore.seedRecord(.completed, GameMode.classic, classicEasy, SeedSource.level(1), day: eightAgo,
                                    hour: 9, seconds: 412, newBest: true),
            HistoryStore.seedRecord(.completed, GameMode.killer, Difficulty.preset(Preset.easy), SeedSource.level(1),
                                    day: eightAgo, hour: 20, seconds: 689, newBest: true),
            HistoryStore.seedRecord(.completed, GameMode.classic, medium, SeedSource.infinite(1), day: threeAgo,
                                    hour: 10, seconds: 503, newBest: true, streak: 1),
            HistoryStore.seedRecord(.skipped, GameMode.classic, classicEasy, SeedSource.infinite(5), day: threeAgo,
                                    hour: 13, seconds: 95, streak: 0),
            HistoryStore.seedRecord(.abandoned, GameMode.killer, medium, SeedSource.level(2), day: threeAgo,
                                    hour: 18, seconds: 318),
            HistoryStore.seedRecord(.completed, GameMode.classic, classicCustom, SeedSource.infinite(3),
                                    day: yesterday, hour: 9, seconds: 640, streak: 2),
            HistoryStore.seedRecord(.completed, GameMode.classic, classicHard, SeedSource.level(4), day: yesterday,
                                    hour: 14, seconds: 1210, mistakes: 3, hints: 2, newBest: true),
            HistoryStore.seedRecord(.completed, GameMode.killer, killerCustom, SeedSource.infinite(2),
                                    day: yesterday, hour: 20, seconds: 845, streak: 1),
        ]
        var seeded = HistoryLog()
        for entry in entries {
            seeded.append(entry)
        }
        log = seeded
        save()
    }

    private static func dayStart(daysBefore days: Int, today: Date, calendar: Calendar) -> Date {
        let shifted: Date = calendar.date(byAdding: .day, value: -days, to: today)
            ?? today.addingTimeInterval(TimeInterval(-days * 86_400))
        return calendar.startOfDay(for: shifted)
    }

    private static func seedRecord(_ outcome: HistoryOutcome, _ mode: GameMode, _ difficulty: Difficulty,
                                   _ source: SeedSource, day: Date, hour: Int, seconds: Int, mistakes: Int = 0,
                                   hints: Int = 0, newBest: Bool = false, streak: Int? = nil) -> HistoryRecord {
        let endedAt: Int = Int(day.timeIntervalSince1970) + hour * 3600
        let request = GenerationRequest(mode: mode, difficulty: difficulty, source: source)
        return HistoryRecord(outcome: outcome, request: request, baseSeedHex: SaveGame.hex(UInt64(endedAt)),
                             startedAt: endedAt - seconds - 120, endedAt: endedAt, seconds: seconds,
                             mistakes: mistakes, hints: hints, assisted: hints > 0, errorHints: true,
                             newBest: newBest, streak: streak)
    }

    /// Y2 redesign §11 Y3a: while the file holds records that could not be read, it is first copied to
    /// `backup-history/` (an earlier backup is kept, `FileStore.preserve`) and the copy verified; if that fails the
    /// file is not rewritten (the write fails). Once a rewrite after a verified backup succeeded, the file holds
    /// exactly `log`.
    @discardableResult
    private func save() -> Bool {
        guard let data = log.encoded() else {
            lastWriteSucceeded = false
            files.noteWriteFailure()
            return false
        }
        let pendingBackup: Bool = log.droppedOnDecode > 0 && files.exists(HistoryStore.fileName)
        if pendingBackup && !files.preserve(HistoryStore.fileName, inSubdirectory: HistoryStore.backupDirectory) {
            NSLog("HistoryStore: backup of %@ failed; the file is not rewritten", HistoryStore.fileName)
            lastWriteSucceeded = false
            files.noteWriteFailure()
            return false
        }
        lastWriteSucceeded = files.write(data, to: HistoryStore.fileName)
        if lastWriteSucceeded && log.droppedOnDecode > 0 {
            // The skipped records are in the verified backup; the file now holds exactly these records.
            log = HistoryLog(records: log.records)
        }
        return lastWriteSucceeded
    }
}
