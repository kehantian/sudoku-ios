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

/// Outcome of `StoreMigration.migrate(directory:)` (fix-review M3).
public struct StoreMigrationResult: Hashable, Sendable {
    /// What `run` returns: the existing info, or the info the migration writes (or will write once it completes).
    public let info: StoreInfo
    /// Legacy files found in the directory (empty when `store.json` was already current).
    public let legacyFiles: [String]
    /// One line per failed step ("backup-v1: ...", "<file>: ..."); empty when the migration completed.
    public let failures: [String]
    /// True when this call wrote `store.json`.
    public let markerWritten: Bool

    public init(info: StoreInfo, legacyFiles: [String], failures: [String], markerWritten: Bool) {
        self.info = info
        self.legacyFiles = legacyFiles
        self.failures = failures
        self.markerWritten = markerWritten
    }

    /// The migration is not complete: `store.json` was not written, the legacy files must stay untouched until a
    /// later launch completes it.
    public var isIncomplete: Bool {
        return !failures.isEmpty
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
    /// The marker is written only when every backup copy succeeded (fix-review M3); see `migrate(directory:)` for
    /// the failures. The returned info is the one the directory should have (also when the marker is not written yet).
    @discardableResult
    public static func run(directory: URL) -> StoreInfo {
        return migrate(directory: directory).info
    }

    /// `run` with its outcome (fix-review M3). Legacy files are never modified, moved or deleted. A backup copy that
    /// fails (for example `backup-v1` is an ordinary file) is reported in `failures` and `store.json` is NOT written,
    /// so the next launch retries the migration; copies already made are kept (a later run skips them).
    public static func migrate(directory: URL) -> StoreMigrationResult {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let infoURL = directory.appendingPathComponent(infoFileName, isDirectory: false)
        if let data = try? Data(contentsOf: infoURL),
           let existing = try? JSONDecoder().decode(StoreInfo.self, from: data),
           existing.dataVersion >= StoreInfo.currentVersion {
            return StoreMigrationResult(info: existing, legacyFiles: [], failures: [], markerWritten: false)
        }

        var present: [String] = []
        for name in legacyFiles {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if fm.fileExists(atPath: url.path) {
                present.append(name)
            }
        }

        let info: StoreInfo
        var failures: [String] = []
        if present.isEmpty {
            info = StoreInfo(dataVersion: StoreInfo.currentVersion, migratedFrom: nil)
        } else {
            let backup = directory.appendingPathComponent(backupDirectoryName, isDirectory: true)
            var isDirectory: ObjCBool = false
            let backupExists: Bool = fm.fileExists(atPath: backup.path, isDirectory: &isDirectory)
            if backupExists && !isDirectory.boolValue {
                failures.append(backupDirectoryName + ": exists and is not a directory")
            } else {
                do {
                    try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                } catch {
                    failures.append(backupDirectoryName + ": " + error.localizedDescription)
                }
            }
            if failures.isEmpty {
                for name in present {
                    let source = directory.appendingPathComponent(name, isDirectory: false)
                    let target = backup.appendingPathComponent(name, isDirectory: false)
                    if fm.fileExists(atPath: target.path) { continue }
                    do {
                        try fm.copyItem(at: source, to: target)
                    } catch {
                        failures.append(name + ": " + error.localizedDescription)
                        // A partial copy made by this call would be kept as "already backed up" next time.
                        if fm.fileExists(atPath: target.path) {
                            try? fm.removeItem(at: target)
                        }
                    }
                }
            }
            info = StoreInfo(dataVersion: StoreInfo.currentVersion, migratedFrom: 1)
        }

        var markerWritten = false
        if failures.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            do {
                let data: Data = try encoder.encode(info)
                try data.write(to: infoURL, options: .atomic)
                markerWritten = true
            } catch {
                failures.append(infoFileName + ": " + error.localizedDescription)
            }
        }
        return StoreMigrationResult(info: info, legacyFiles: present, failures: failures, markerWritten: markerWritten)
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
