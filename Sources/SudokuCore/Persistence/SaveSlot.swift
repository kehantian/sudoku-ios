import Foundation

/// Save slots (PLAN-v2 §7.4): one slot for sudoku level games (and legacy random games) in `current.json`,
/// plus one slot per infinite stream in `save-inf-<mode>-<difficultyKey>.json`.
///
/// Minefield (K-M8, plan §6.5): its own level slot `mine` and its infinite slots `inf-minefield-<difficultyKey>`,
/// stored with the file prefix `mf-` (`mf-mine.json`, `mf-inf-minefield-easy.json`). Builds without the minefield
/// mode only know `current.json` and `save-`, so they never see (and never quarantine) those files.
public enum SaveSlot {
    /// The level slot, stored in `current.json` (the v0.1 file name).
    public static let main: String = "main"
    public static let mainFileName: String = "current.json"
    /// The minefield level slot (K-M8), stored in `mf-mine.json`.
    public static let mine: String = "mine"
    private static let filePrefix: String = "save-"
    private static let minefieldFilePrefix: String = "mf-"
    private static let minefieldInfinitePrefix: String = "inf-" + GameMode.minefield.rawValue + "-"
    private static let fileSuffix: String = ".json"

    /// `.level` / `.random` → "main" ("mine" for minefield); `.infinite` → "inf-<mode>-<difficulty.key>".
    public static func key(for request: GenerationRequest) -> String {
        switch request.source {
        case .level, .random:
            return request.mode == .minefield ? SaveSlot.mine : SaveSlot.main
        case .infinite:
            return "inf-" + request.mode.rawValue + "-" + request.difficulty.key
        }
    }

    /// True for the level slots: "main" (sudoku) and "mine" (minefield).
    public static func isLevelSlot(_ key: String) -> Bool {
        return key == SaveSlot.main || key == SaveSlot.mine
    }

    /// True for the keys of minefield slots: "mine" and "inf-minefield-<difficultyKey>" (non-empty key).
    public static func isMinefieldKey(_ key: String) -> Bool {
        if key == SaveSlot.mine { return true }
        return key.hasPrefix(SaveSlot.minefieldInfinitePrefix) && key.count > SaveSlot.minefieldInfinitePrefix.count
    }

    /// "main" → "current.json"; a minefield key → "mf-<key>.json"; any other key → "save-<key>.json".
    public static func fileName(_ key: String) -> String {
        if key == SaveSlot.main { return SaveSlot.mainFileName }
        if isMinefieldKey(key) { return SaveSlot.minefieldFilePrefix + key + SaveSlot.fileSuffix }
        return SaveSlot.filePrefix + key + SaveSlot.fileSuffix
    }

    /// Inverse of `fileName(_:)`; nil for every other file name. The `mf-` prefix is accepted only for minefield
    /// keys and the `save-` prefix only for the other keys, so `save-mine.json` is not the minefield slot.
    public static func key(fromFileName name: String) -> String? {
        if name == SaveSlot.mainFileName { return SaveSlot.main }
        if let key = stripped(name, prefix: SaveSlot.minefieldFilePrefix) {
            return isMinefieldKey(key) ? key : nil
        }
        guard let key = stripped(name, prefix: SaveSlot.filePrefix) else { return nil }
        if key == SaveSlot.main || isMinefieldKey(key) { return nil }
        return key
    }

    /// The key between `prefix` and ".json"; nil when the name does not have that shape, the key is empty or
    /// contains "/".
    private static func stripped(_ name: String, prefix: String) -> String? {
        guard name.hasPrefix(prefix), name.hasSuffix(SaveSlot.fileSuffix) else { return nil }
        let length = name.count - prefix.count - SaveSlot.fileSuffix.count
        if length <= 0 { return nil }
        let key = String(name.dropFirst(prefix.count).dropLast(SaveSlot.fileSuffix.count))
        if key.isEmpty || key.contains("/") { return nil }
        return key
    }
}
