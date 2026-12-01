import Foundation

/// Save slots (PLAN-v2 §7.4): one slot for level games (and legacy random games) in `current.json`,
/// plus one slot per infinite stream in `save-inf-<mode>-<difficultyKey>.json`.
public enum SaveSlot {
    /// The level slot, stored in `current.json` (the v0.1 file name).
    public static let main: String = "main"
    public static let mainFileName: String = "current.json"
    private static let filePrefix: String = "save-"
    private static let fileSuffix: String = ".json"

    /// `.level` / `.random` → "main"; `.infinite` → "inf-<mode>-<difficulty.key>".
    public static func key(for request: GenerationRequest) -> String {
        switch request.source {
        case .level:
            return SaveSlot.main
        case .random:
            return SaveSlot.main
        case .infinite:
            return "inf-" + request.mode.rawValue + "-" + request.difficulty.key
        }
    }

    /// "main" → "current.json"; any other key → "save-<key>.json".
    public static func fileName(_ key: String) -> String {
        if key == SaveSlot.main { return SaveSlot.mainFileName }
        return SaveSlot.filePrefix + key + SaveSlot.fileSuffix
    }

    /// Inverse of `fileName(_:)`; nil for every other file name.
    public static func key(fromFileName name: String) -> String? {
        if name == SaveSlot.mainFileName { return SaveSlot.main }
        guard name.hasPrefix(SaveSlot.filePrefix), name.hasSuffix(SaveSlot.fileSuffix) else { return nil }
        let length = name.count - SaveSlot.filePrefix.count - SaveSlot.fileSuffix.count
        if length <= 0 { return nil }
        let key = String(name.dropFirst(SaveSlot.filePrefix.count).dropLast(SaveSlot.fileSuffix.count))
        if key.isEmpty || key == SaveSlot.main || key.contains("/") { return nil }
        return key
    }
}
