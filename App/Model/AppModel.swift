import Foundation
import Observation
import SudokuCore

/// App-wide state: navigation path, stores, the single saved game.
@MainActor
@Observable
final class AppModel {
    private static let saveFileName = SaveSlot.mainFileName

    var path: [Route] = []
    private(set) var selectedMode: GameMode
    /// Request of the saved game (observable; changes only when another game is saved).
    private(set) var savedRequest: GenerationRequest? = nil

    let config: UITestConfig
    let progress: ProgressStore
    let settings: SettingsStore
    let infinite: InfiniteStore

    /// The full saved game; not observed (it changes after every move).
    @ObservationIgnored private(set) var savedGame: SaveGame? = nil
    @ObservationIgnored private var randomCounter: UInt64 = 0
    private let files: FileStore

    init(config: UITestConfig) {
        let store: FileStore = config.isUITest ? FileStore.temporary() : FileStore.standard()
        // One-time v0.1 -> v0.2 step (backup-v1/, store.json) before any store reads its file.
        StoreMigration.run(directory: store.directory)
        let settingsStore = SettingsStore(files: store)
        self.config = config
        self.files = store
        self.progress = ProgressStore(files: store)
        self.settings = settingsStore
        self.infinite = InfiniteStore(files: store)
        self.selectedMode = settingsStore.lastMode

        if let data = store.read(AppModel.saveFileName), let save = SaveCodec.decode(data) {
            savedGame = save
            savedRequest = save.request
        }
        if config.seedProgress {
            progress.seedForUITests()
        }
        if let name = config.fixture {
            path = [Route.game(GameLaunch.fixture(name))]
        }
    }

    // MARK: - Navigation

    func selectMode(_ mode: GameMode) {
        if selectedMode != mode {
            selectedMode = mode
        }
        settings.setLastMode(mode)
    }

    func openLevels(_ preset: Preset) {
        path.append(Route.levels(selectedMode, preset))
    }

    func startLevel(mode: GameMode, preset: Preset, level: Int) {
        path.append(Route.game(GameLaunch.generate(AppModel.levelRequest(mode: mode, preset: preset, level: level))))
    }

    func startRandom(mode: GameMode, difficulty: Difficulty) {
        let request = GenerationRequest(mode: mode, difficulty: difficulty, source: SeedSource.random(nextRandomSeed()))
        path.append(Route.game(GameLaunch.generate(request)))
    }

    func startCustom(mode: GameMode, classic: ClassicCustom, killer: KillerCustom) {
        settings.setCustom(classic: classic, killer: killer)
        let difficulty: Difficulty
        switch mode {
        case .classic:
            difficulty = Difficulty.customClassic(classic.clamped)
        case .killer:
            difficulty = Difficulty.customKiller(killer.clamped)
        }
        startRandom(mode: mode, difficulty: difficulty)
    }

    func resumeSaved() {
        guard savedGame != nil else { return }
        path.append(Route.game(GameLaunch.resume))
    }

    /// Leaves the game screen (back to the level grid, or home).
    func leaveGame() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    /// Replaces the game screen on top of the stack with the game that follows `request`
    /// (next level, or another random game with the same difficulty).
    func playNext(after request: GenerationRequest) {
        guard let next = nextRequest(after: request) else {
            leaveGame()
            return
        }
        if !path.isEmpty {
            path.removeLast()
        }
        path.append(Route.game(GameLaunch.generate(next)))
    }

    /// Next level (nil after the last level), a new random game for legacy random games,
    /// or the next index of an infinite stream.
    func nextRequest(after request: GenerationRequest) -> GenerationRequest? {
        switch request.source {
        case .level(let n):
            if n >= LevelCatalog.levelCount { return nil }
            return GenerationRequest(mode: request.mode, difficulty: request.difficulty, source: SeedSource.level(n + 1))
        case .random:
            return GenerationRequest(mode: request.mode, difficulty: request.difficulty,
                                     source: SeedSource.random(nextRandomSeed()))
        case .infinite(let n):
            return GenerationRequest(mode: request.mode, difficulty: request.difficulty,
                                     source: SeedSource.infinite(max(1, n) + 1))
        }
    }

    static func levelRequest(mode: GameMode, preset: Preset, level: Int) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: Difficulty.preset(preset), source: SeedSource.level(level))
    }

    /// Random seed for new random games (`-uitest-seed` makes it deterministic).
    func nextRandomSeed() -> UInt64 {
        if let base = config.seed {
            let value = base &+ randomCounter
            randomCounter &+= 1
            return value
        }
        return UInt64.random(in: UInt64.min...UInt64.max)
    }

    // MARK: - Saved game

    func storeSave(_ save: SaveGame) {
        savedGame = save
        if savedRequest != save.request {
            savedRequest = save.request
        }
        guard let data = try? SaveCodec.encode(save) else { return }
        files.write(data, to: AppModel.saveFileName)
    }

    func clearSave() {
        savedGame = nil
        if savedRequest != nil {
            savedRequest = nil
        }
        files.delete(AppModel.saveFileName)
    }

    /// True if the saved game is level `level` of (mode, preset).
    func isSavedLevel(mode: GameMode, preset: Preset, level: Int) -> Bool {
        guard let request = savedRequest else { return false }
        return request == AppModel.levelRequest(mode: mode, preset: preset, level: level)
    }

    // MARK: - Progress

    func recordStarted(_ request: GenerationRequest) {
        guard let preset = request.difficulty.preset else { return }
        if case .level(let n) = request.source {
            progress.markPlayed(mode: request.mode, preset: preset, level: n)
        }
    }

    func recordCompleted(_ request: GenerationRequest, seconds: Int, hints: Int) {
        guard let preset = request.difficulty.preset else { return }
        if case .level(let n) = request.source {
            progress.markCompleted(mode: request.mode, preset: preset, level: n, seconds: seconds, hints: hints)
        }
    }
}
