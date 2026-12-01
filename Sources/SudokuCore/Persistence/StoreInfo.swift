import Foundation

/// `store.json`: version of the data directory (`{"dataVersion":2,"migratedFrom":1}`).
public struct StoreInfo: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 2

    public var dataVersion: Int
    /// 1 when the directory held v0.1 files at the first v0.2 launch; nil for a fresh install.
    public var migratedFrom: Int?

    public init(dataVersion: Int, migratedFrom: Int? = nil) {
        self.dataVersion = dataVersion
        self.migratedFrom = migratedFrom
    }
}

/// One-time migration of the data directory and the "never overwrite what could not be read" rule
/// (PLAN-v2 §8.2 rules 4-6). Uses `FileManager` only; no existing file is modified or deleted by `run`.
public enum StoreMigration {
    /// The files v0.1 wrote.
    public static let legacyFiles: [String] = ["current.json", "progress.json", "settings.json"]
    public static let infoFileName: String = "store.json"
    public static let backupDirectoryName: String = "backup-v1"
    public static let unreadableSuffix: String = ".unreadable"

    /// Runs once per data directory:
    /// - `store.json` readable with `dataVersion >= 2` (including a future version): nothing is touched.
    /// - otherwise: if any legacy file exists, copies it into `backup-v1/` (files already there are kept)
    ///   and writes `{"dataVersion":2,"migratedFrom":1}`; a fresh directory gets `{"dataVersion":2}`.
    @discardableResult
    public static func run(directory: URL) -> StoreInfo {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let infoURL = directory.appendingPathComponent(infoFileName, isDirectory: false)
        if let data = try? Data(contentsOf: infoURL),
           let existing = try? JSONDecoder().decode(StoreInfo.self, from: data),
           existing.dataVersion >= StoreInfo.currentVersion {
            return existing
        }

        var present: [String] = []
        for name in legacyFiles {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if fm.fileExists(atPath: url.path) {
                present.append(name)
            }
        }

        let info: StoreInfo
        if present.isEmpty {
            info = StoreInfo(dataVersion: StoreInfo.currentVersion, migratedFrom: nil)
        } else {
            let backup = directory.appendingPathComponent(backupDirectoryName, isDirectory: true)
            try? fm.createDirectory(at: backup, withIntermediateDirectories: true)
            for name in present {
                let source = directory.appendingPathComponent(name, isDirectory: false)
                let target = backup.appendingPathComponent(name, isDirectory: false)
                if fm.fileExists(atPath: target.path) { continue }
                try? fm.copyItem(at: source, to: target)
            }
            info = StoreInfo(dataVersion: StoreInfo.currentVersion, migratedFrom: 1)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(info) {
            try? data.write(to: infoURL, options: .atomic)
        }
        return info
    }

    /// Renames `<name>` to `<name>.unreadable` (replacing an older one) if it exists and is non-empty.
    /// Called by a store when the file exists but fails to decode, before the store starts with defaults.
    /// Returns true if the file was moved.
    @discardableResult
    public static func quarantine(_ name: String, in directory: URL) -> Bool {
        let fm = FileManager.default
        let source = directory.appendingPathComponent(name, isDirectory: false)
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return false }
        let target = directory.appendingPathComponent(name + unreadableSuffix, isDirectory: false)
        if fm.fileExists(atPath: target.path) {
            try? fm.removeItem(at: target)
        }
        do {
            try fm.moveItem(at: source, to: target)
            return true
        } catch {
            return false
        }
    }
}
