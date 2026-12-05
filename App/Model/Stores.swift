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
        if isProtected(name) { return false }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try data.write(to: url(name), options: .atomic)
            writeCounts[name, default: 0] += 1
            return true
        } catch {
            return false
        }
    }

    func delete(_ name: String) {
        if isProtected(name) { return }
        try? FileManager.default.removeItem(at: url(name))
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

    /// Copies `name` into `<directory>/<subdirectory>/` unless a file of that name is already there.
    func copy(_ name: String, toSubdirectory subdirectory: String) {
        let folder = directory.appendingPathComponent(subdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(name, isDirectory: false)
        if FileManager.default.fileExists(atPath: target.path) { return }
        try? FileManager.default.copyItem(at: url(name), to: target)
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
    func quarantine(_ name: String) {
        if isProtected(name) { return }
        StoreMigration.quarantine(name, in: directory)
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

@MainActor
@Observable
final class ProgressStore {
    private static let fileName = "progress.json"

    /// Level records (Core `LevelProgress`, persisted as the bare v0.1 dictionary).
    private(set) var progress: LevelProgress
    /// False when the last write of `progress.json` failed (fix-review H2).
    @ObservationIgnored private(set) var lastWriteSucceeded: Bool = true
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        self.progress = ProgressStore.load(files: files)
    }

    private static func load(files: FileStore) -> LevelProgress {
        guard let data = files.read(ProgressStore.fileName) else { return LevelProgress() }
        if let loaded = LevelProgress.decode(data) {
            return loaded
        }
        files.quarantine(ProgressStore.fileName)
        return LevelProgress()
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

    private func save() {
        guard let data = progress.encoded() else {
            lastWriteSucceeded = false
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
        loaded.schemaVersion = SettingsData.currentVersion
        return loaded
    }

    var highlightErrors: Bool { return data.highlightErrors }
    var lastMode: GameMode { return data.lastMode }
    var classicCustom: ClassicCustom { return data.classicCustom }
    var killerCustom: KillerCustom { return data.killerCustom }
    var showTimer: Bool { return data.showTimer }
    var haptics: Bool { return data.haptics }
    var appearance: AppearanceSetting { return data.appearance }
    /// 自动提示 (APP-18): the idle hint on the game screen.
    var idleHint: Bool { return data.idleHint }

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

    func setCustom(classic: ClassicCustom, killer: KillerCustom) {
        data.classicCustom = classic.clamped
        data.killerCustom = killer.clamped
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
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        self.progress = InfiniteStore.load(files: files)
    }

    /// True when the save of `request` is for an infinite puzzle whose outcome is already committed (fix-review H2).
    func isStale(_ request: GenerationRequest) -> Bool {
        return progress.isStale(request)
    }

    private static func load(files: FileStore) -> InfiniteProgress {
        guard let data = files.read(InfiniteStore.fileName) else { return InfiniteProgress() }
        if let loaded = InfiniteProgress.decode(data) {
            return loaded
        }
        files.quarantine(InfiniteStore.fileName)
        return InfiniteProgress()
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
        let result: (streak: Int, newBestStreak: Bool, newBestTime: Bool) =
            updated.recordCompleted(mode: mode, difficulty: difficulty, index: index, seconds: seconds, assisted: assisted)
        progress = updated
        save()
        return result
    }

    func recordSkipped(mode: GameMode, difficulty: Difficulty, index: Int) {
        var updated: InfiniteProgress = progress
        updated.recordSkipped(mode: mode, difficulty: difficulty, index: index)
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
            return
        }
        lastWriteSucceeded = files.write(data, to: InfiniteStore.fileName)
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
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        self.log = HistoryStore.load(files: files)
    }

    /// Absent = empty. Unreadable or from a newer schema: quarantined, start empty.
    private static func load(files: FileStore) -> HistoryLog {
        guard let data = files.read(HistoryStore.fileName) else { return HistoryLog() }
        if let loaded = HistoryLog.decode(data) {
            return loaded
        }
        files.quarantine(HistoryStore.fileName)
        return HistoryLog()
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

    @discardableResult
    private func save() -> Bool {
        guard let data = log.encoded() else { return false }
        if log.droppedOnDecode > 0 {
            // Keep what could not be read (no-op once the backup exists).
            files.copy(HistoryStore.fileName, toSubdirectory: HistoryStore.backupDirectory)
        }
        return files.write(data, to: HistoryStore.fileName)
    }
}
