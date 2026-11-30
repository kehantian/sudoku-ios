import Foundation
import Observation
import SudokuCore

/// JSON files in `Application Support/Sudoku/` (or a fresh temporary directory for UI tests).
final class FileStore {
    let directory: URL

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

    func write(_ data: Data, to name: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url(name), options: .atomic)
    }

    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: url(name))
    }

    func readJSON<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = read(name) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func writeJSON<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        write(data, to: name)
    }
}

/// Per-level progress record (`progress.json`, key "<mode>/<preset>/<level>").
struct LevelRecord: Codable, Hashable {
    var completed: Bool
    /// 0 until the first completion.
    var bestSeconds: Int
    var hints: Int
}

@MainActor
@Observable
final class ProgressStore {
    private static let fileName = "progress.json"

    private(set) var records: [String: LevelRecord] = [:]
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        if let loaded = files.readJSON([String: LevelRecord].self, from: ProgressStore.fileName) {
            records = loaded
        }
    }

    static func key(mode: GameMode, preset: Preset, level: Int) -> String {
        return mode.rawValue + "/" + preset.rawValue + "/" + String(level)
    }

    func record(mode: GameMode, preset: Preset, level: Int) -> LevelRecord? {
        return records[ProgressStore.key(mode: mode, preset: preset, level: level)]
    }

    func completedCount(mode: GameMode, preset: Preset) -> Int {
        let prefix = mode.rawValue + "/" + preset.rawValue + "/"
        var n = 0
        for (key, value) in records where value.completed && key.hasPrefix(prefix) {
            n += 1
        }
        return n
    }

    /// Lowest level that is not completed yet, nil if every level is done.
    func nextLevel(mode: GameMode, preset: Preset) -> Int? {
        for level in 1...LevelCatalog.levelCount {
            let done = record(mode: mode, preset: preset, level: level)?.completed ?? false
            if !done { return level }
        }
        return nil
    }

    /// A level game was started ("played").
    func markPlayed(mode: GameMode, preset: Preset, level: Int) {
        let key = ProgressStore.key(mode: mode, preset: preset, level: level)
        if records[key] != nil { return }
        records[key] = LevelRecord(completed: false, bestSeconds: 0, hints: 0)
        save()
    }

    func markCompleted(mode: GameMode, preset: Preset, level: Int, seconds: Int, hints: Int) {
        let key = ProgressStore.key(mode: mode, preset: preset, level: level)
        let time = max(1, seconds)
        var record = records[key] ?? LevelRecord(completed: false, bestSeconds: 0, hints: hints)
        if !record.completed || record.bestSeconds <= 0 || time < record.bestSeconds {
            record.bestSeconds = time
            record.hints = hints
        }
        record.completed = true
        records[key] = record
        save()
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
        records = seeded
        save()
    }

    private func save() {
        files.writeJSON(records, to: ProgressStore.fileName)
    }
}

/// Persisted settings (`settings.json`).
struct SettingsData: Codable, Hashable {
    var highlightErrors: Bool
    var lastMode: GameMode
    var classicCustom: ClassicCustom
    var killerCustom: KillerCustom

    static let defaults = SettingsData(highlightErrors: true, lastMode: .classic,
                                       classicCustom: ClassicCustom(), killerCustom: KillerCustom())
}

@MainActor
@Observable
final class SettingsStore {
    private static let fileName = "settings.json"

    private(set) var data: SettingsData
    private let files: FileStore

    init(files: FileStore) {
        self.files = files
        let loaded = files.readJSON(SettingsData.self, from: SettingsStore.fileName) ?? SettingsData.defaults
        self.data = SettingsData(highlightErrors: loaded.highlightErrors,
                                 lastMode: loaded.lastMode,
                                 classicCustom: loaded.classicCustom.clamped,
                                 killerCustom: loaded.killerCustom.clamped)
    }

    var highlightErrors: Bool { return data.highlightErrors }
    var lastMode: GameMode { return data.lastMode }
    var classicCustom: ClassicCustom { return data.classicCustom }
    var killerCustom: KillerCustom { return data.killerCustom }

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

    private func save() {
        files.writeJSON(data, to: SettingsStore.fileName)
    }
}
