import Foundation
import SudokuCore

/// The classic-only rules of the first Vision cut against the shared model (PLAN-visionos §7.4), and the creation of
/// the app's `AppModel`. Nothing here edits shared code; the rules are applied around it.
@MainActor
enum VisionStorage {
    /// Prefix of a parked killer save. `SaveSlot.key(fromFileName:)` knows only `current.json` and `save-*.json`, so
    /// the slot scan of `AppModel` ignores these files.
    nonisolated static let parkedPrefix: String = "parked-killer-"

    /// §7.4 rule 2: a killer game found in the level slot (`current.json`, shared by both modes) is renamed to a
    /// parked file name before `AppModel` exists, so classic play can neither resume it, overwrite it, nor record
    /// it as abandoned. Nothing is deleted and no existing parked file is ever replaced. Returns the parked file's
    /// name, nil when nothing was parked (no file, a classic save, an unreadable file, or the move failed).
    ///
    /// The mode is read leniently (`request.mode` of the JSON), so a killer save this build cannot fully decode (a
    /// newer schema, say) is parked too instead of being quarantined as unreadable by the slot scan.
    @discardableResult
    nonisolated static func parkKillerLevelSave(in directory: URL, now: Date = Date()) -> String? {
        let fm: FileManager = FileManager.default
        let source: URL = directory.appendingPathComponent(SaveSlot.mainFileName, isDirectory: false)
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return nil }
        guard savedMode(data) == GameMode.killer.rawValue else { return nil }
        let stamp: Int = Int(now.timeIntervalSince1970)
        var attempt: Int = 0
        while attempt < 1000 {
            let suffix: String = attempt == 0 ? "" : "-" + String(attempt)
            let name: String = parkedPrefix + "current-" + String(stamp) + suffix + ".json"
            let target: URL = directory.appendingPathComponent(name, isDirectory: false)
            if !fm.fileExists(atPath: target.path) {
                do {
                    // `moveItem` fails when the target exists; it never replaces a file.
                    try fm.moveItem(at: source, to: target)
                    return name
                } catch {
                    NSLog("VisionStorage: could not park the killer save: %@", error.localizedDescription)
                    return nil
                }
            }
            attempt += 1
        }
        return nil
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

    /// Names of the parked killer saves in `directory`, sorted.
    nonisolated static func parkedFiles(in directory: URL) -> [String] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { (name: String) -> Bool in name.hasPrefix(parkedPrefix) }.sorted()
    }

    /// §7.4 rule 1: the Vision cut has no mode switch; a stored `lastMode` other than classic (data inherited from
    /// the iPad build) is set to classic in the local store.
    static func pinClassic(_ app: AppModel) {
        if app.settings.lastMode != GameMode.classic || app.selectedMode != GameMode.classic {
            app.selectMode(GameMode.classic)
        }
    }

    /// The app's model on `store`: the killer save is parked first, then the shared `AppModel` opens the store, then
    /// the mode is pinned to classic.
    static func makeAppModel(config: UITestConfig, files store: FileStore) -> AppModel {
        parkKillerLevelSave(in: store.directory)
        let app: AppModel = AppModel(config: config, files: store)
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

/// Vision-only debug launch arguments, used by the CI board screenshots (`.github/workflows/vision.yml`):
/// - `-vision-ring auto|corner|<0...80>`: after the game loads, select a cell and open the digit ring on it
///   (`VisionRingRules.debugRingCell`). Honoured only in a `-uitest*` launch (hermetic store).
/// - `-vision-window open`: the hub opens the board with `openWindow` + `dismissWindow`, the plan's fallback for
///   `pushWindow` (V4), instead of `pushWindow`.
struct VisionLaunchOptions: Equatable {
    var ring: VisionRingRequest? = nil
    var opensBoardWithOpenWindow: Bool = false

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
    }

    static func fromProcess() -> VisionLaunchOptions {
        return VisionLaunchOptions(arguments: ProcessInfo.processInfo.arguments)
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
