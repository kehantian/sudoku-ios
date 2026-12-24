import Foundation
import Observation
import os
import SudokuCore

/// What the home screen needs of the most recently written save slot (no full `GameState`).
struct SaveSummary: Equatable {
    let slot: String
    let request: GenerationRequest
    let elapsedSeconds: Int
    /// 81 cell values (0 = empty).
    let values: [UInt8]
    /// 81 flags: the cell is a given.
    let givens: [Bool]
    /// Number of non-empty cells.
    let filled: Int
    /// Minefield (M6): the 81 clues of the puzzle (0...8 on open cells, -1 elsewhere), so the home mini board draws
    /// numbers, beads and rings; [] in the sudoku modes.
    let clues: [Int8]
    /// Killer: the cells of every cage, so the home mini board shows a new killer save as killer (polish P4, A7); []
    /// in the other modes, whose puzzles have no cages.
    let cages: [[Int]]
    /// The hero's fill ring: filled cells / 81; minefield: mine marks / 9N (at most 1).
    let progress: Double

    init(slot: String, save: SaveGame) {
        let cells: [CellState] = save.state.cells
        var values: [UInt8] = []
        var givens: [Bool] = []
        var filled = 0
        values.reserveCapacity(cells.count)
        givens.reserveCapacity(cells.count)
        for cell in cells {
            values.append(cell.value)
            givens.append(cell.isGiven)
            if cell.value != 0 {
                filled += 1
            }
        }
        self.slot = slot
        self.request = save.request
        self.elapsedSeconds = save.elapsedSeconds
        self.values = values
        self.givens = givens
        self.filled = filled
        self.cages = save.state.puzzle.cages.map { (cage: Cage) -> [Int] in cage.cells }
        if save.request.mode == GameMode.minefield, let board = MinefieldBoard(puzzle: save.state.puzzle) {
            self.clues = board.clues
            var marked: Int = 0
            for cell in cells where cell.value == MineRules.mineValue {
                marked += 1
            }
            let total: Int = max(1, 9 * board.n)
            self.progress = min(1.0, Double(marked) / Double(total))
        } else {
            self.clues = []
            self.progress = Double(filled) / 81.0
        }
    }
}

/// Result of finishing a game, computed once at completion (the victory screen reads only this).
struct CompletionSummary: Equatable {
    let seconds: Int
    let hints: Int
    let mistakes: Int
    /// First completion of a level, or a faster time than the stored best (level or infinite bucket).
    let isNewBestTime: Bool
    /// A stored best time existed before this run (APP-8, KT Q3): read before the progress write. With
    /// `isNewBestTime` it tells a first clear from a beaten best; false for random and stale infinite completions.
    let hadBestTime: Bool
    /// Streak after this puzzle (infinite games only; nil for level and legacy random games).
    let streak: Int?
    let isNewBestStreak: Bool
}

/// Why `AppModel.apply(_:)` stopped (Y2 redesign §11 Y3a). Every step before the failing one is on disk; nothing
/// after it was attempted. The pass that called `apply` uploads nothing.
enum SyncApplyError: Error, Equatable {
    /// The verified copy of a slot file into `sync-replaced/` failed: no slot file was written, moved or deleted.
    case backupFailed(slot: String)
    /// A retired slot file could not be removed after its backup.
    case retireFailed(slot: String)
    /// The server's save could not be written into its slot.
    case slotWriteFailed(slot: String)
    /// `infinite.json`, `progress.json` or `history.json` could not be written.
    case storeWriteFailed(file: String)
}

/// App-wide state: selected tab, navigation path, stores, save slots (PLAN-v2 §7.4, §8.4).
@MainActor
@Observable
final class AppModel {
    /// Selected root tab; in memory only, so a cold start opens 「游戏」 (PLAN-tabbar D5).
    var selectedTab: AppTab = AppTab.play
    /// Navigation path of the 「游戏」 tab.
    var path: [Route] = []
    /// How the game on top of `path` was opened (polish P11, B10); nil = no zoom. Every push sets it, and 下一关 / 下一题
    /// keep it. Not observed: it changes together with `path`, and the game screen reads it once, when it is made.
    @ObservationIgnored private(set) var gameOpener: GameOpener? = nil
    /// Navigation path of the 「教学」 tab; in memory only, like `path` (PLAN-e4 §3.1).
    var learnPath: [LessonLink] = []
    private(set) var selectedMode: GameMode

    /// Keys of the slot files on disk ("main", "inf-<mode>-<difficulty>"). Observable.
    private(set) var slotKeys: Set<String> = []
    /// The most recently written slot (home's continue button). Refreshed when the slot or request changes, on
    /// pause/leave and when the home comes on screen (`refreshRecentFromMemory`), not after every move.
    private(set) var recent: SaveSummary? = nil
    /// Request of the game in the main slot (level grid ring). Observable.
    private(set) var mainRequest: GenerationRequest? = nil
    /// Request of the game in the minefield level slot `mine` (M6, K-M8: the minefield level grid ring). Observable.
    private(set) var mineRequest: GenerationRequest? = nil
    /// Raised by every home-screen quick action (APP-14, `perform`): screens close their own presentations (自定义
    /// sheet, lesson sheet, the game menu's confirmation dialogs) when it changes.
    private(set) var quickActionToken: Int = 0

    let config: UITestConfig
    let progress: ProgressStore
    let settings: SettingsStore
    let infinite: InfiniteStore
    /// Ended games (「记录」, PLAN-tabbar §5.3).
    let history: HistoryStore

    /// Decoded saves by slot key; not observed (the active game's entry changes after every move).
    @ObservationIgnored private var slotCache: [String: SaveGame] = [:]
    /// Y2 redesign S3: slots whose non-empty file could neither be decoded nor quarantined (or not be read at all) in
    /// this session. Sticky: `syncLocal()` reports them `.unreadable`, so sync never overwrites or uploads them.
    @ObservationIgnored private(set) var unreadableSlots: Set<String> = []
    /// Tickets of off-main game loads (fix-review H1): only the newest, uncancelled load of the active game applies.
    @ObservationIgnored private var loadGate: GameLoadGate = GameLoadGate()
    private let files: FileStore
    /// K20 / S8: the v0.1 migration did not complete in this session (its legacy files are protected): no sync.
    let migrationIncomplete: Bool
    /// iCloud sync passes (Y2 redesign §11 Y3b). Inert without a store (this build's production launches, UI tests).
    let sync: SyncCoordinator

    convenience init(config: UITestConfig) {
        let store: FileStore = config.isUITest ? FileStore.temporary() : FileStore.standard()
        self.init(config: config, files: store, syncStore: SyncCoordinator.productionStoreFactory(config: config))
    }

    /// Opens `store` (AppTests reopen a store to check what a relaunch reads back from disk; review fixes).
    /// `syncStore` makes the sync store of an account (hosted tests inject an `InMemorySyncStore`); nil: no sync.
    init(config: UITestConfig, files store: FileStore, syncStore: SyncStoreFactory? = nil) {
        // One-time v0.1 -> v0.2 step (backup-v1/, store.json) before any store reads its file. If a backup copy failed
        // (fix-review M3) no marker was written: the next launch retries, and until then this session never writes,
        // deletes or renames the legacy files (their only copies).
        let migration: StoreMigrationResult = StoreMigration.migrate(directory: store.directory)
        if migration.isIncomplete {
            store.protectedNames = Set(migration.legacyFiles)
            NSLog("StoreMigration incomplete, retried at the next launch: %@", migration.failures.joined(separator: "; "))
        }
        let settingsStore = SettingsStore(files: store)
        self.config = config
        self.files = store
        self.migrationIncomplete = migration.isIncomplete
        self.sync = SyncCoordinator(files: store, makeStore: syncStore)
        self.progress = ProgressStore(files: store)
        self.settings = settingsStore
        self.infinite = InfiniteStore(files: store)
        self.history = HistoryStore(files: store)
        self.selectedMode = settingsStore.lastMode

        loadSlots()

        if config.seedProgress {
            progress.seedForUITests()
        } else if config.seedFarProgress {
            progress.seedFarForUITests()
        }
        if config.errorsOff {
            settings.setErrorsForUITests(false)
        }
        if config.seedInfinite || config.seedSave {
            seedSavesForUITests()
        }
        if config.seedHistory {
            history.seedForUITests(now: Date(), calendar: Calendar.current)
        }
        if let name = config.fixture {
            // Fixture launches always show the game of tab 1 (path is empty here, so this pre-populates it).
            selectedTab = AppTab.play
            pushGame(GameLaunch.fixture(name))
        } else {
            selectedTab = config.initialTab ?? AppTab.play
        }
        // B2 "Order at launch": migration, stores and slots are loaded; only now may sync start (its first pass is
        // asked for after the first frame, `RootView`).
        sync.attach(self)
    }

    // MARK: - Navigation

    func selectMode(_ mode: GameMode) {
        if selectedMode != mode {
            selectedMode = mode
        }
        settings.setLastMode(mode)
    }

    /// 「教学」 on a lesson card (E4b pushes `LessonView` for the link).
    func openLesson(_ id: LessonID, card: Int = 0) {
        selectedTab = AppTab.learn
        learnPath = [LessonLink(lesson: id, card: max(0, card))]
    }

    func openLevels(_ preset: Preset) {
        path.append(Route.levels(selectedMode, preset))
    }

    /// Home's 无限 tile: the infinite picker of the selected mode.
    func openInfinite() {
        path.append(Route.infinite(selectedMode))
    }

    func startLevel(mode: GameMode, preset: Preset, level: Int) {
        pushGame(GameLaunch.generate(AppModel.levelRequest(mode: mode, preset: preset, level: level)))
    }

    /// A tap on a tile of the level list: `startLevel`, opened from that tile (`gameOpener`).
    func openLevelTile(mode: GameMode, preset: Preset, level: Int) {
        startLevel(mode: mode, preset: preset, level: level)
        gameOpener = GameOpener.levelTile
    }

    /// Resumes the stream's in-progress puzzle, or generates the puzzle at its cursor.
    func startInfinite(mode: GameMode, difficulty: Difficulty) {
        pushGame(infiniteLaunch(mode: mode, difficulty: difficulty))
    }

    /// Custom sheet: remembers the values, then starts (or resumes) the stream of exactly these parameters.
    /// `minefield` nil keeps (and uses) the stored minefield values.
    func startCustomInfinite(mode: GameMode, classic: ClassicCustom, killer: KillerCustom,
                             minefield: MinefieldCustom? = nil) {
        settings.setCustom(classic: classic, killer: killer, minefield: minefield)
        let mine: MinefieldCustom = minefield ?? settings.minefieldCustom
        startInfinite(mode: mode, difficulty: AppModel.customDifficulty(mode: mode, classic: classic, killer: killer,
                                                                        minefield: mine))
    }

    /// Home's continue button: the most recently written slot. The slot is read first (fix-review H2): a stale
    /// infinite save (its puzzle is already completed or skipped) or an unreadable one is retired instead, `recent`
    /// moves on, and false is returned.
    @discardableResult
    func resumeRecent() -> Bool {
        guard let summary = recent else { return false }
        guard loadSave(summary.slot) != nil else { return false }
        pushGame(GameLaunch.resume(summary.slot))
        return true
    }

    /// What the home hero starts when there is no save: the first unfinished level of the selected mode
    /// (简单 first, then the next preset with an unfinished level); when every level of the mode is done (F7),
    /// the mode's 简单 infinite stream at its cursor. The hero's text and `startHero()` both use this value.
    /// Pure read (safe in view bodies).
    func heroStartRequest() -> GenerationRequest {
        let mode: GameMode = selectedMode
        for preset in Preset.allCases {
            if let level = progress.nextLevel(mode: mode, preset: preset) {
                return AppModel.levelRequest(mode: mode, preset: preset, level: level)
            }
        }
        let easy = Difficulty.preset(Preset.easy)
        let index: Int = infinite.cursor(mode: mode, difficulty: easy)
        return GenerationRequest(mode: mode, difficulty: easy, source: SeedSource.infinite(index))
    }

    /// Home hero: resume the most recent slot, else start `heroStartRequest()`, opened from the card (`gameOpener`).
    func startHero() {
        launchHero()
        gameOpener = GameOpener.homeCard
    }

    private func launchHero() {
        if recent != nil && resumeRecent() {
            return
        }
        let request: GenerationRequest = heroStartRequest()
        switch request.source {
        case .level(let n):
            if let preset = request.difficulty.preset {
                startLevel(mode: request.mode, preset: preset, level: n)
            } else {
                pushGame(GameLaunch.generate(request))
            }
        case .infinite:
            // F7: every level of the mode is done -> the mode's 简单 infinite stream (resumes its slot if any).
            startInfinite(mode: request.mode, difficulty: request.difficulty)
        case .random:
            pushGame(GameLaunch.generate(request))
        }
    }

    // MARK: - Home-screen quick actions (APP-14, PLAN-shortcuts §2)

    /// Performs a quick action (cold or warm launch alike). A game that is left is paused and saved by its screen
    /// (`GameView` scene phase / `onDisappear`); a game still generating is dropped by the load gate. No action ever
    /// generates into a slot that holds a save (`playMode` rule 3).
    func perform(_ action: QuickAction) {
        quickActionToken += 1
        switch action {
        case .resume:
            performResume()
        case .classic:
            playMode(GameMode.classic)
        case .killer:
            playMode(GameMode.killer)
        case .minefield:
            playMode(GameMode.minefield)
        case .learn:
            selectedTab = AppTab.learn
            learnPath = []
        }
    }

    /// 「继续游戏」: the most recent save, on the 游戏 tab. Its game already open stays as it is; no save (or a stale or
    /// unreadable one, `resumeRecent` false) shows home.
    private func performResume() {
        selectedTab = AppTab.play
        guard let summary = recent else {
            path = []
            return
        }
        if openGameSlot() == summary.slot {
            return
        }
        path = []
        resumeRecent()
    }

    /// 「经典数独」 / 「杀手数独」 / 「雷区数独」 (KT: resume that mode's unfinished game, else start a new one, no
    /// confirmation):
    /// 1. the open game is of `mode` and unfinished: it stays;
    /// 2. else the newest save of `mode` is resumed;
    /// 3. else the home hero's next game of `mode` (`heroStartRequest`). A level game whose slot (the shared main
    ///    slot) still holds an unfinished game of the other mode would replace that save silently, so the mode's level
    ///    grid opens instead (the player chooses there, as today); infinite starts resume their own slot anyway.
    ///    Minefield levels have their own slot (`mine`), so they never meet a sudoku save.
    func playMode(_ mode: GameMode) {
        selectMode(mode)
        selectedTab = AppTab.play
        if let open = openGameSlot(), knownRequest(slot: open)?.mode == mode {
            return
        }
        if let slot = newestSlot(mode: mode) {
            path = [Route.game(GameLaunch.resume(slot))]
            gameOpener = nil
            return
        }
        let request: GenerationRequest = heroStartRequest()
        switch request.source {
        case .level(let n):
            if slotKeys.contains(SaveSlot.key(for: request)) {
                if let preset = request.difficulty.preset {
                    path = [Route.levels(mode, preset)]
                } else {
                    path = []
                }
                return
            }
            path = []
            if let preset = request.difficulty.preset {
                startLevel(mode: mode, preset: preset, level: n)
            } else {
                pushGame(GameLaunch.generate(request))
            }
        case .infinite:
            path = []
            startInfinite(mode: request.mode, difficulty: request.difficulty)
        case .random:
            path = []
            if !slotKeys.contains(SaveSlot.key(for: request)) {
                pushGame(GameLaunch.generate(request))
            }
        }
    }

    /// The slot of the newest readable save of `mode` (modification date, ties by key), or nil. Reads (and may retire
    /// or quarantine) slot files: actions only, never view bodies.
    func newestSlot(mode: GameMode) -> String? {
        var dated: [(key: String, date: Date)] = []
        for key in slotKeys {
            let date: Date = files.modificationDate(SaveSlot.fileName(key)) ?? Date.distantPast
            dated.append((key: key, date: date))
        }
        dated.sort { (a: (key: String, date: Date), b: (key: String, date: Date)) -> Bool in
            if a.date != b.date {
                return a.date > b.date
            }
            return a.key < b.key
        }
        for entry in dated {
            if let save = loadSave(entry.key), save.request.mode == mode {
                return entry.key
            }
        }
        return nil
    }

    /// The slot of the game on top of the 「游戏」 stack while that slot holds its unfinished save; nil for any other
    /// top (home, level grid, picker), a fixture, a game still generating, or a finished game (its slot is retired).
    func openGameSlot() -> String? {
        guard let top = path.last, case .game(let launch) = top else { return nil }
        switch launch {
        case .generate(let request):
            let slot: String = SaveSlot.key(for: request)
            guard slotKeys.contains(slot), knownRequest(slot: slot) == request else { return nil }
            return slot
        case .resume(let slot):
            return slotKeys.contains(slot) ? slot : nil
        case .fixture:
            return nil
        }
    }

    /// Leaves the game screen (back to the level grid, or home).
    func leaveGame() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    /// Replaces the game screen on top of the stack (`GameScreen` gives it a fresh identity per launch). The new game
    /// goes back to where the old one was opened from.
    func replaceTop(with launch: GameLaunch) {
        let opener: GameOpener? = gameOpener
        if !path.isEmpty {
            path.removeLast()
        }
        pushGame(launch)
        gameOpener = opener
    }

    /// The single place where a game screen is pushed onto tab 1's stack (PLAN-tabbar §1.3; fallback F2 of §3
    /// would present the game here instead).
    private func pushGame(_ launch: GameLaunch) {
        path.append(Route.game(launch))
        gameOpener = nil
    }

    /// Completion sheet's primary button: the next level; for infinite and legacy random games the stream's
    /// in-progress puzzle or its next index (the cursor is already past the finished puzzle).
    func playNext(after request: GenerationRequest) {
        switch request.source {
        case .level:
            guard let next = nextRequest(after: request) else {
                leaveGame()
                return
            }
            replaceTop(with: GameLaunch.generate(next))
        case .random, .infinite:
            replaceTop(with: infiniteLaunch(mode: request.mode, difficulty: request.difficulty))
        }
    }

    /// 跳过 (infinite games only): breaks the streak, advances the cursor, adds a `skipped` history record from
    /// `snapshot` (the closed game's `GameModel.snapshot()`), clears the slot and replaces the game with the
    /// stream's next puzzle. The caller closes its `GameModel` first (a closed game never saves).
    /// `record == false` (fixtures) only replaces the game.
    /// Fix-review H2: the history record is written first (once per puzzle), then the progress; the slot is deleted
    /// only when both are on disk, and a puzzle whose outcome is already committed is not recorded again.
    func skipInfinite(_ request: GenerationRequest, record: Bool, snapshot: SaveGame) {
        guard case .infinite(let n) = request.source else { return }
        if record {
            var durable = true
            if !infinite.isStale(request) {
                if !history.containsEnded(request, outcome: HistoryOutcome.skipped) {
                    durable = history.append(HistoryLog.skipped(from: snapshot, endedAt: AppModel.nowSeconds(),
                                                                errorHints: settings.highlightErrors))
                }
                infinite.recordSkipped(mode: request.mode, difficulty: request.difficulty, index: n)
                durable = durable && infinite.lastWriteSucceeded
            }
            retireSave(for: request, durable: durable)
            requestSync(SyncTrigger.gameEnded)
        }
        replaceTop(with: infiniteLaunch(mode: request.mode, difficulty: request.difficulty))
    }

    /// `.resume(slot)` if the stream has a readable in-progress puzzle, else `.generate(.infinite(cursor))`.
    /// Called from actions only (it may decode, and quarantine, the slot file).
    func infiniteLaunch(mode: GameMode, difficulty: Difficulty) -> GameLaunch {
        let slot: String = AppModel.infiniteSlot(mode: mode, difficulty: difficulty)
        if slotKeys.contains(slot), loadSave(slot) != nil {
            return GameLaunch.resume(slot)
        }
        let index: Int = infinite.cursor(mode: mode, difficulty: difficulty)
        let request = GenerationRequest(mode: mode, difficulty: difficulty, source: SeedSource.infinite(index))
        return GameLaunch.generate(request)
    }

    /// Next level (nil after the last level). Infinite and legacy random games continue through
    /// `infiniteLaunch` instead (see `playNext`).
    func nextRequest(after request: GenerationRequest) -> GenerationRequest? {
        switch request.source {
        case .level(let n):
            if n >= LevelCatalog.levelCount { return nil }
            return GenerationRequest(mode: request.mode, difficulty: request.difficulty, source: SeedSource.level(n + 1))
        case .random:
            return nil
        case .infinite:
            return nil
        }
    }

    static func levelRequest(mode: GameMode, preset: Preset, level: Int) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: Difficulty.preset(preset), source: SeedSource.level(level))
    }

    /// The (clamped) custom difficulty of `mode` for the given sheet values (`minefield` defaults to
    /// `MinefieldCustom()` for callers that have no minefield values).
    static func customDifficulty(mode: GameMode, classic: ClassicCustom, killer: KillerCustom,
                                 minefield: MinefieldCustom = MinefieldCustom()) -> Difficulty {
        switch mode {
        case .classic:
            return Difficulty.customClassic(classic.clamped)
        case .killer:
            return Difficulty.customKiller(killer.clamped)
        case .minefield:
            return Difficulty.customMinefield(minefield.clamped)
        }
    }

    /// Slot key of the infinite stream (mode, difficulty).
    static func infiniteSlot(mode: GameMode, difficulty: Difficulty) -> String {
        let request = GenerationRequest(mode: mode, difficulty: difficulty, source: SeedSource.infinite(1))
        return SaveSlot.key(for: request)
    }

    // MARK: - Save slots

    /// The save of `slot`: from the cache, else decoded from its file. A file that is missing or cannot be used
    /// is dropped (an unreadable one is renamed to `<name>.unreadable`, §8.2 rule 5); if it was the home's
    /// `recent`, that is recomputed from the newest remaining valid slot. Not for view bodies.
    func loadSave(_ slot: String) -> SaveGame? {
        if let save = readSlot(slot) {
            return save
        }
        if recent?.slot == slot {
            setRecent(newestValidSummary())
        }
        return nil
    }

    /// Writes `save` to the slot of its request. `recent` follows when the slot or request changed, or when
    /// `refreshRecent` is set (pause / leave), so the home board is current without re-rendering on every move.
    /// The written save is stamped (`updatedAt`, Y2 redesign §6): `now`, but never at or below the stamp of the save it
    /// replaces in this slot, and within `0...SyncedSave.maxStamp`. A failed write stops sync for the session
    /// (`FileStore.sessionWriteFailed`, S8).
    func storeSave(_ save: SaveGame, refreshRecent: Bool, now: Int = AppModel.nowSeconds()) {
        // Polish P5 (C6): measure only. Instruments shows how long one save (encode + write) takes.
        let signpost: OSSignpostIntervalState = AppModel.saveSignposter.beginInterval("storeSave")
        defer { AppModel.saveSignposter.endInterval("storeSave", signpost) }
        let slot: String = SaveSlot.key(for: save.request)
        var stamped: SaveGame = save
        stamped.updatedAt = AppModel.nextSaveStamp(previous: previousSaveStamp(slot: slot, incoming: save), now: now)
        slotCache[slot] = stamped
        if !slotKeys.contains(slot) {
            slotKeys.insert(slot)
        }
        noteLevelSlot(slot, request: stamped.request)
        if let data = try? SaveCodec.encode(stamped) {
            files.write(data, to: SaveSlot.fileName(slot))
        } else {
            files.noteWriteFailure()
        }
        let current: SaveSummary? = recent
        if refreshRecent || current?.slot != slot || current?.request != stamped.request {
            setRecent(SaveSummary(slot: slot, save: stamped))
        }
    }

    /// Signposts of `storeSave` (polish P5, C6; Instruments > os_signpost, category "Save"). Measuring only.
    nonisolated static let saveSignposter: OSSignposter = OSSignposter(subsystem: "com.kehantian.sudoku",
                                                                       category: "Save")

    /// The stamp a save written at `now` gets (Y2 redesign §6): `min(maxStamp, max(now, previous + 1))`, never
    /// negative. So continuing a game that came from a device with a fast clock still wins afterwards.
    nonisolated static func nextSaveStamp(previous: Int?, now: Int) -> Int {
        var stamp: Int = now
        if let previous = previous, previous >= now {
            let (next, overflow) = previous.addingReportingOverflow(1)
            stamp = overflow ? previous : next
        }
        return min(SyncedSave.maxStamp, max(0, stamp))
    }

    /// The stamp of the save `storeSave` is about to replace in `slot`: the cached save's `updatedAt`, else the slot
    /// file's (decoded only when nothing is cached), a legacy save without one counting as its file's modification
    /// date (sync plan B2); the incoming save's own stamp, if it has one, counts too.
    private func previousSaveStamp(slot: String, incoming: SaveGame) -> Int? {
        var stamps: [Int] = []
        if let own = incoming.updatedAt {
            stamps.append(own)
        }
        if let cached = slotCache[slot] {
            if let stamp = cached.updatedAt ?? fileStamp(slot) {
                stamps.append(stamp)
            }
        } else if files.exists(SaveSlot.fileName(slot)) {
            let onDisk: SaveGame? = files.read(SaveSlot.fileName(slot)).flatMap { (data: Data) -> SaveGame? in
                SaveCodec.decode(data)
            }
            if let stamp = onDisk?.updatedAt ?? fileStamp(slot) {
                stamps.append(stamp)
            }
        }
        return stamps.max()
    }

    /// The modification date of the slot's file in unix seconds (the effective stamp of a legacy save).
    private func fileStamp(_ slot: String) -> Int? {
        guard let date = files.modificationDate(SaveSlot.fileName(slot)) else { return nil }
        let seconds: Double = date.timeIntervalSince1970
        guard seconds.isFinite else { return nil }
        return Int(min(Double(SyncedSave.maxStamp), max(0, seconds)))
    }

    /// True once any store, save-slot or other file write or delete failed in this session (K20 / S8: such a
    /// session does not sync). Sticky.
    var sessionWriteFailed: Bool {
        return files.sessionWriteFailed
    }

    /// Finished or skipped game (fix-review H2): deletes its slot (`clearSave`) once the outcome is on disk
    /// (`durable`); if a progress or history write failed, the slot only leaves memory, so the file survives and the
    /// next launch can still finish (and count) the puzzle.
    private func retireSave(for request: GenerationRequest, durable: Bool) {
        if durable {
            clearSave(for: request)
            return
        }
        let slot: String = SaveSlot.key(for: request)
        dropSlot(slot)
        if recent?.slot == slot {
            setRecent(newestValidSummary())
        }
    }

    /// Deletes the slot of `request` (finished or skipped game). F2: the slot also leaves `slotKeys` and the
    /// cache, `mainRequest` is cleared for the main slot, and `recent` falls back to the newest remaining
    /// valid slot (or nil) when it pointed at this slot.
    func clearSave(for request: GenerationRequest) {
        let slot: String = SaveSlot.key(for: request)
        files.delete(SaveSlot.fileName(slot))
        dropSlot(slot)
        if recent?.slot == slot {
            setRecent(newestValidSummary())
        }
    }

    /// True if the infinite stream (mode, difficulty) has an in-progress puzzle on disk. Pure read.
    func hasSave(mode: GameMode, difficulty: Difficulty) -> Bool {
        return slotKeys.contains(AppModel.infiniteSlot(mode: mode, difficulty: difficulty))
    }

    /// Request stored in `slot` if it is already known (no file access; safe in view bodies).
    func knownRequest(slot: String) -> GenerationRequest? {
        if let summary = recent, summary.slot == slot {
            return summary.request
        }
        if slot == SaveSlot.main, let request = mainRequest {
            return request
        }
        if slot == SaveSlot.mine, let request = mineRequest {
            return request
        }
        return slotCache[slot]?.request
    }

    /// True if the level slot of `mode` (main for classic and killer, mine for minefield) holds level `level` of
    /// (mode, preset).
    func isSavedLevel(mode: GameMode, preset: Preset, level: Int) -> Bool {
        let wanted: GenerationRequest = AppModel.levelRequest(mode: mode, preset: preset, level: level)
        let slot: String = SaveSlot.key(for: wanted)
        let stored: GenerationRequest? = slot == SaveSlot.mine ? mineRequest : mainRequest
        guard let request = stored else { return false }
        return request == wanted
    }

    /// Keeps `mainRequest` / `mineRequest` in step with what a level slot now holds (no-op for other slots).
    private func noteLevelSlot(_ slot: String, request: GenerationRequest?) {
        if slot == SaveSlot.main && mainRequest != request {
            mainRequest = request
        }
        if slot == SaveSlot.mine && mineRequest != request {
            mineRequest = request
        }
    }

    /// Launch scan (F5): slot files newest first, decoded until one is valid (unreadable ones are quarantined);
    /// that one becomes `recent`. The main slot is then read for `mainRequest` (also quarantining an unreadable
    /// v0.1 `current.json`). Other slot files are decoded lazily.
    private func loadSlots() {
        var keys: Set<String> = []
        for name in files.list() {
            if let key = SaveSlot.key(fromFileName: name) {
                keys.insert(key)
            }
        }
        slotKeys = keys
        setRecent(newestValidSummary())
        if slotKeys.contains(SaveSlot.main) {
            _ = readSlot(SaveSlot.main)
        }
        if slotKeys.contains(SaveSlot.mine) {
            _ = readSlot(SaveSlot.mine)
        }
    }

    /// Cache, else file. On failure the slot is dropped (and an unreadable, non-empty file quarantined).
    /// A stale infinite save (its index is below the stream's committed cursor: completed or skipped already, e.g. the
    /// app stopped before the slot was deleted) is retired the same way (fix-review H2), so no resume path (home's
    /// continue, the infinite picker, the completion sheet's next, the launch scan) can replay it.
    /// Never touches `recent`.
    private func readSlot(_ slot: String) -> SaveGame? {
        if let cached = slotCache[slot] {
            if infinite.isStale(cached.request) {
                retireStaleSlot(slot)
                return nil
            }
            return cached
        }
        let name: String = SaveSlot.fileName(slot)
        guard let data = files.read(name) else {
            if !files.isAbsentOrEmpty(name) {
                // There, but not readable: never overwritten or uploaded by sync (S3).
                unreadableSlots.insert(slot)
            }
            dropSlot(slot)
            return nil
        }
        if let save = SaveCodec.decode(data), SaveSlot.key(for: save.request) == slot {
            if infinite.isStale(save.request) {
                retireStaleSlot(slot)
                return nil
            }
            slotCache[slot] = save
            if !slotKeys.contains(slot) {
                slotKeys.insert(slot)
            }
            noteLevelSlot(slot, request: save.request)
            return save
        }
        if !files.quarantine(name) {
            // A non-empty file that is neither decoded nor moved away (S3).
            unreadableSlots.insert(slot)
        }
        dropSlot(slot)
        return nil
    }

    /// A stale slot leaves memory; its file is moved to `sync-replaced/` (Y2 redesign Q5: copied there and verified,
    /// then removed; also with sync off) only while `infinite.json` is known to be on disk (after a failed write the
    /// in-memory cursor is ahead of the file, and the next launch decides again). If the copy fails the file stays.
    private func retireStaleSlot(_ slot: String) {
        if infinite.lastWriteSucceeded {
            let name: String = SaveSlot.fileName(slot)
            if files.backUp(name, toSubdirectory: FileStore.syncReplacedDirectory) {
                files.delete(name)
            } else if files.exists(name) {
                NSLog("AppModel: stale slot %@ kept, its copy to %@ failed", name, FileStore.syncReplacedDirectory)
            }
        }
        dropSlot(slot)
    }

    private func dropSlot(_ slot: String) {
        slotCache[slot] = nil
        if slotKeys.contains(slot) {
            slotKeys.remove(slot)
        }
        noteLevelSlot(slot, request: nil)
    }

    /// Newest slot file (modification date, ties by key) whose save is valid; invalid ones are dropped on the way.
    /// `pinned`: slots on screen (§3.4, `syncPinnedSlots`). They are never read through `readSlot` (which retires a
    /// stale one, Y3b review 1 note 1): a cached save that is not stale still counts, otherwise the slot is skipped and
    /// left alone.
    private func newestValidSummary(sparing pinned: Set<String> = []) -> SaveSummary? {
        var dated: [(key: String, date: Date)] = []
        for key in slotKeys {
            let date: Date = files.modificationDate(SaveSlot.fileName(key)) ?? Date.distantPast
            dated.append((key: key, date: date))
        }
        dated.sort { (a: (key: String, date: Date), b: (key: String, date: Date)) -> Bool in
            if a.date != b.date {
                return a.date > b.date
            }
            return a.key < b.key
        }
        for entry in dated {
            if pinned.contains(entry.key) {
                if let cached = slotCache[entry.key], !infinite.isStale(cached.request) {
                    return SaveSummary(slot: entry.key, save: cached)
                }
                continue
            }
            if let save = readSlot(entry.key) {
                return SaveSummary(slot: entry.key, save: save)
            }
        }
        return nil
    }

    /// The home comes on screen (polish P6, B4): its 「继续」 card catches up with the save in memory, so an interactive
    /// swipe-back shows the board as it is now while the game is still on screen, before its pause saves it. `storeSave`
    /// caches every move, so nothing is read, written or retired here. The save is that of the game being left (still
    /// on top of the stack during a swipe), else the card's own. Without a card nothing happens: a card never appears
    /// here, so the page keeps its size. A cancelled swipe leaves a card that is only newer. The clock is that of the
    /// last move; the pause may still add the seconds since.
    func refreshRecentFromMemory() {
        guard let shown = recent else { return }
        let slot: String = openGameSlot() ?? shown.slot
        guard let save = slotCache[slot], !infinite.isStale(save.request) else { return }
        setRecent(SaveSummary(slot: slot, save: save))
    }

    private func setRecent(_ summary: SaveSummary?) {
        if recent != summary {
            recent = summary
        }
    }

    // MARK: - Sync, local side (Y2 redesign §11 Y3a)

    /// The local data of a pass (§3.6), read from the stores and slot files as they are now. A store whose file was not
    /// read completely or whose last write failed, and a slot in `unreadableSlots`, is `.unreadable` (S3). Every slot
    /// file is read (stale infinite saves are retired on the way, as on any read); a save written before sync existed
    /// carries its file's modification date as `updatedAt`. Settings are not synced (K5).
    /// A `pinned` slot (the game on screen, Y3b) that is already loaded is taken from memory instead, so a pass never
    /// retires it as stale under a cursor another device advanced (§3.4: a pinned ended game is left alone entirely);
    /// it leaves once the screen is gone, like any stale slot.
    func syncLocal(pinned: Set<String> = []) -> SyncLocal {
        let progressDoc: SyncLocalDoc<LevelProgress> = progress.isFullyRead && progress.lastWriteSucceeded
            ? SyncLocalDoc<LevelProgress>.value(progress.progress)
            : SyncLocalDoc<LevelProgress>.unreadable
        let infiniteDoc: SyncLocalDoc<InfiniteProgress> = infinite.isFullyRead && infinite.lastWriteSucceeded
            ? SyncLocalDoc<InfiniteProgress>.value(infinite.progress)
            : SyncLocalDoc<InfiniteProgress>.unreadable
        let historyDoc: SyncLocalDoc<[HistoryRecord]> = history.isFullyRead && history.lastWriteSucceeded
            ? SyncLocalDoc<[HistoryRecord]>.value(history.log.records)
            : SyncLocalDoc<[HistoryRecord]>.unreadable
        var saves: [String: SyncLocalDoc<SaveGame>] = [:]
        let keys: [String] = slotKeys.sorted()
        for slot in keys {
            let read: SaveGame?
            if pinned.contains(slot), let onScreen = slotCache[slot] {
                read = onScreen
            } else {
                read = readSlot(slot)
            }
            guard var save = read else { continue }
            if save.updatedAt == nil {
                save.updatedAt = fileStamp(slot) ?? 0
            }
            saves[slot] = SyncLocalDoc<SaveGame>.value(save)
        }
        for slot in unreadableSlots {
            saves[slot] = SyncLocalDoc<SaveGame>.unreadable
        }
        return SyncLocal(progress: progressDoc, infinite: infiniteDoc, history: historyDoc, saves: saves)
    }

    /// Applies a plan of `SyncPlanner.plan` to the local files, in this fixed order (§11 Y3a; review-2 note 3):
    /// 1. every slot of `backUpSlots` and `retireSlots` is copied to `sync-replaced/` and verified; one failed copy
    ///    throws before any slot file is touched;
    /// 2. the files of `retireSlots` are removed (each already has its copy), then `writeSaves` are written, so a slot
    ///    that is both retired and rewritten ends with the new save; the slot cache, `slotKeys`, `mainRequest` and
    ///    `recent` follow;
    /// 3. `infinite.json`, 4. `progress.json`, 5. `history.json`.
    /// Throws at the first failed step; the steps before it stay on disk (the next pass recomputes from both sides).
    /// `pinned` (the slots on screen, `syncPinnedSlots`): pinned slots are never read, retired or written by `apply` or
    /// its `recent` recompute (the planner leaves them out of the plan; the recompute spares them, Y3b review 1 note 1).
    func apply(_ plan: SyncPlan, pinned: Set<String> = []) throws {
        // 1. Verified backups.
        let backups: [String] = Set(plan.backUpSlots).union(plan.retireSlots).sorted()
        for slot in backups {
            guard files.backUp(SaveSlot.fileName(slot), toSubdirectory: FileStore.syncReplacedDirectory) else {
                throw SyncApplyError.backupFailed(slot: slot)
            }
        }

        // 2. Slot files: retire first, then write.
        let retired: [String] = plan.retireSlots.sorted()
        let written: [String] = plan.writeSaves.keys.sorted()
        if !retired.isEmpty || !written.isEmpty {
            defer {
                setRecent(newestValidSummary(sparing: pinned))
            }
            for slot in retired {
                guard files.delete(SaveSlot.fileName(slot)) else {
                    throw SyncApplyError.retireFailed(slot: slot)
                }
                dropSlot(slot)
            }
            for slot in written {
                guard let save = plan.writeSaves[slot], SaveSlot.key(for: save.request) == slot,
                      let data = try? SaveCodec.encode(save) else {
                    throw SyncApplyError.slotWriteFailed(slot: slot)
                }
                guard files.write(data, to: SaveSlot.fileName(slot)) else {
                    throw SyncApplyError.slotWriteFailed(slot: slot)
                }
                slotCache[slot] = save
                if !slotKeys.contains(slot) {
                    slotKeys.insert(slot)
                }
                noteLevelSlot(slot, request: save.request)
            }
        }

        // 3.-5. The stores.
        if let merged = plan.infinite, !infinite.apply(merged: merged) {
            throw SyncApplyError.storeWriteFailed(file: "infinite.json")
        }
        if let merged = plan.progress, !progress.apply(merged: merged) {
            throw SyncApplyError.storeWriteFailed(file: "progress.json")
        }
        if let merged = plan.history, !history.apply(merged: merged) {
            throw SyncApplyError.storeWriteFailed(file: "history.json")
        }
    }

    // MARK: - Sync, coordinator side (Y2 redesign §11 Y3b)

    /// Asks the sync coordinator for a pass (B4 triggers; it decides whether one runs).
    func requestSync(_ trigger: SyncTrigger) {
        sync.trigger(trigger)
    }

    /// 「iCloud 同步」 on or off (B5; the settings row is slice Y4b). Off cancels a running pass; on resets the sync
    /// state (a halt included), recreates the store and runs a pass at once.
    func setSyncEnabled(_ on: Bool) {
        if settings.iCloudSync == on { return }
        settings.setICloudSync(on)
        if on {
            sync.enable()
        } else {
            sync.disable()
        }
    }

    /// The slots a pass must not replace or write (§3.4 "pinned"): those of the game on top of the 「游戏」 stack. That
    /// is `openGameSlot()`, plus the slot a `.generate` launch will write even while its generation is still in flight
    /// (before `GameModel.didStart` writes it, `beginGameLoad`), plus the slot of a `.resume` launch before its game
    /// is loaded. Fixtures write no slot.
    func syncPinnedSlots() -> Set<String> {
        var pinned: Set<String> = []
        if let open = openGameSlot() {
            pinned.insert(open)
        }
        if let top = path.last, case .game(let launch) = top {
            switch launch {
            case .generate(let request):
                pinned.insert(SaveSlot.key(for: request))
            case .resume(let slot):
                pinned.insert(slot)
            case .fixture:
                break
            }
        }
        return pinned
    }

    /// Step C of a pass (§3.1), synchronous on the main actor: the pinned slots, the local data as it is now, the plan
    /// against the documents just fetched, then the plan applied in its fixed order. Throws when the apply failed (the
    /// pass then uploads nothing).
    func syncExchange(_ documents: [SyncDocument]) throws -> SyncExchangeResult {
        let pinned: Set<String> = syncPinnedSlots()
        let local: SyncLocal = syncLocal(pinned: pinned)
        let plan: SyncPlan = SyncPlanner.plan(local: local, server: documents, pinnedSlots: pinned)
        try apply(plan, pinned: pinned)
        return plan.exchangeResult
    }

    // MARK: - Home aggregates (stats strip)

    /// Completed levels plus completed infinite puzzles, both modes.
    var totalSolved: Int {
        return progress.totalCompleted() + infinite.totalCompleted
    }

    /// Highest current infinite streak over every bucket of both modes.
    var highestCurrentStreak: Int {
        return infinite.highestCurrentStreak
    }

    /// Best infinite streak ever over every bucket of both modes.
    var bestStreakEver: Int {
        return infinite.bestStreakEver
    }

    // MARK: - Progress

    /// A freshly generated game is shown (`GameModel.didStart`, before its first save). An unfinished game in the
    /// same slot is about to be replaced: it becomes an `abandoned` history record (if it was played for at least
    /// `HistoryLog.abandonMinimumSeconds`). Then a level game is marked played.
    func recordStarted(_ request: GenerationRequest) {
        recordAbandoned(replacedBy: request)
        guard let preset = request.difficulty.preset else { return }
        if case .level(let n) = request.source {
            progress.markPlayed(mode: request.mode, preset: preset, level: n)
        }
    }

    /// Reads the old save of the slot `request` will write (before the new game overwrites it) and appends its
    /// `abandoned` record; `endedAt` is the slot file's modification date (its last write).
    private func recordAbandoned(replacedBy request: GenerationRequest) {
        let slot: String = SaveSlot.key(for: request)
        guard slotKeys.contains(slot) else { return }
        let written: Date? = files.modificationDate(SaveSlot.fileName(slot))
        guard let old = loadSave(slot) else { return }
        let endedAt: Int = Int((written ?? Date()).timeIntervalSince1970)
        if let entry = HistoryLog.abandoned(from: old, endedAt: endedAt, errorHints: settings.highlightErrors) {
            history.append(entry)
        }
    }

    /// Records a finished game, retires its save slot and returns what the victory screen shows. Level: progress
    /// (best time); infinite: stats, streak (`assisted` breaks it) and cursor; legacy random: no progress. Every game,
    /// legacy random included, also gets a `completed` history record with the summary's new-best flag and streak.
    ///
    /// Fix-review H2 (exactly once, durable): the history record is written first (an infinite puzzle that already
    /// has its `completed` record is not appended again), then the progress (an infinite index below the committed
    /// cursor is a no-op in Core); the slot is deleted only when both writes succeeded, otherwise it only leaves
    /// memory. A completion of an already committed infinite puzzle counts nothing and just retires the slot.
    func recordCompleted(_ request: GenerationRequest, baseSeed: UInt64, startedAt: Int?, seconds: Int, hints: Int,
                         mistakes: Int, assisted: Bool) -> CompletionSummary {
        // B4: a game end asks for a pass (exempt from the throttle); it runs after this call, on the written files.
        defer { requestSync(SyncTrigger.gameEnded) }
        if infinite.isStale(request) {
            let bucket: InfiniteStats = infinite.stats(mode: request.mode, difficulty: request.difficulty)
            retireSave(for: request, durable: infinite.lastWriteSucceeded)
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: false,
                                     hadBestTime: false, streak: bucket.currentStreak, isNewBestStreak: false)
        }
        // The values the progress write will produce, computed on copies (the history record goes first).
        let expected: CompletionSummary = previewSummary(request, seconds: seconds, hints: hints, mistakes: mistakes,
                                                         assisted: assisted)
        let entry = HistoryRecord(outcome: HistoryOutcome.completed, request: request,
                                  baseSeedHex: SaveGame.hex(baseSeed), startedAt: startedAt,
                                  endedAt: AppModel.nowSeconds(), seconds: seconds, mistakes: mistakes, hints: hints,
                                  assisted: assisted, errorHints: settings.highlightErrors,
                                  newBest: expected.isNewBestTime, streak: expected.streak)
        var historyWritten = true
        if !history.containsEnded(request, outcome: HistoryOutcome.completed) {
            historyWritten = history.append(entry)
        }
        let summary: CompletionSummary = recordProgress(request, seconds: seconds, hints: hints, mistakes: mistakes,
                                                        assisted: assisted)
        let progressWritten: Bool
        switch request.source {
        case .level:
            progressWritten = request.difficulty.preset == nil || progress.lastWriteSucceeded
        case .random:
            progressWritten = true
        case .infinite:
            progressWritten = infinite.lastWriteSucceeded
        }
        retireSave(for: request, durable: historyWritten && progressWritten)
        return summary
    }

    // MARK: - Game loads (fix-review H1)

    /// A ticket for an off-main game load that is about to start; every earlier load is superseded.
    func beginGameLoad() -> GameLoadGate.Ticket {
        return loadGate.begin()
    }

    /// True when the load holding `ticket` may still show its game for `launch`: not cancelled, still the newest
    /// load, and its game screen is still the top of the 「游戏」 stack. Otherwise the result must be dropped
    /// without recording or saving anything.
    func mayApplyGameLoad(_ ticket: GameLoadGate.Ticket, launch: GameLaunch, isCancelled: Bool) -> Bool {
        let owns: Bool = path.last == Route.game(launch)
        return loadGate.mayCommit(ticket, isCancelled: isCancelled, ownsDestination: owns)
    }

    /// Unix seconds now (history timestamps).
    nonisolated static func nowSeconds() -> Int {
        return Int(Date().timeIntervalSince1970)
    }

    /// The progress part of `recordCompleted` (level and infinite stores).
    private func recordProgress(_ request: GenerationRequest, seconds: Int, hints: Int, mistakes: Int,
                                assisted: Bool) -> CompletionSummary {
        switch request.source {
        case .level(let n):
            var newBest = false
            var hadBest = false
            if let preset = request.difficulty.preset {
                // Read before the write (PLAN-app8 R14).
                hadBest = progress.progress.hasBestTime(mode: request.mode, preset: preset, level: n)
                newBest = progress.markCompleted(mode: request.mode, preset: preset, level: n,
                                                 seconds: seconds, hints: hints)
            }
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: newBest,
                                     hadBestTime: hadBest, streak: nil, isNewBestStreak: false)
        case .random:
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: false,
                                     hadBestTime: false, streak: nil, isNewBestStreak: false)
        case .infinite(let n):
            // Read before the write (PLAN-app8 R14).
            let hadBest: Bool = infinite.progress.hasBestTime(mode: request.mode, difficulty: request.difficulty)
            let result: (streak: Int, newBestStreak: Bool, newBestTime: Bool) =
                infinite.recordCompleted(mode: request.mode, difficulty: request.difficulty, index: n,
                                         seconds: seconds, assisted: assisted)
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes,
                                     isNewBestTime: result.newBestTime, hadBestTime: hadBest, streak: result.streak,
                                     isNewBestStreak: result.newBestStreak)
        }
    }

    /// The summary `recordCompleted` would return, computed on copies of the stores; nothing is written
    /// (fixtures).
    func previewSummary(_ request: GenerationRequest, seconds: Int, hints: Int, mistakes: Int,
                        assisted: Bool) -> CompletionSummary {
        switch request.source {
        case .level(let n):
            var newBest = false
            var hadBest = false
            if let preset = request.difficulty.preset {
                var copy: LevelProgress = progress.progress
                hadBest = copy.hasBestTime(mode: request.mode, preset: preset, level: n)
                newBest = copy.markCompleted(mode: request.mode, preset: preset, level: n,
                                             seconds: seconds, hints: hints)
            }
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: newBest,
                                     hadBestTime: hadBest, streak: nil, isNewBestStreak: false)
        case .random:
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: false,
                                     hadBestTime: false, streak: nil, isNewBestStreak: false)
        case .infinite(let n):
            var copy: InfiniteProgress = infinite.progress
            let hadBest: Bool = copy.hasBestTime(mode: request.mode, difficulty: request.difficulty)
            let result: (streak: Int, newBestStreak: Bool, newBestTime: Bool) =
                copy.recordCompleted(mode: request.mode, difficulty: request.difficulty, index: n,
                                     seconds: seconds, assisted: assisted)
            return CompletionSummary(seconds: seconds, hints: hints, mistakes: mistakes,
                                     isNewBestTime: result.newBestTime, hadBestTime: hadBest, streak: result.streak,
                                     isNewBestStreak: result.newBestStreak)
        }
    }

    // MARK: - UI-test seeding (PLAN-v2 §9.2)

    /// `-uitest-infinite 1` seeds the infinite stats/cursors and writes an in-progress classic 中等 puzzle (index 4);
    /// `-uitest-save 1` writes a main-slot level game. The infinite slot is written first and the main slot last,
    /// and `recent` is then set to the main slot explicitly (no reliance on modification-date ties).
    private func seedSavesForUITests() {
        if config.seedInfinite {
            infinite.seedForUITests()
            let request = GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.medium),
                                            source: SeedSource.infinite(4))
            let save = SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicNotesState(),
                                elapsedSeconds: 128, noteMode: false, selectedCell: nil, assisted: false)
            storeSave(save, refreshRecent: true)
        }
        if config.seedSave {
            let request = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 12)
            let save = SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicProgressState(),
                                elapsedSeconds: 312, noteMode: false, selectedCell: nil, assisted: false)
            storeSave(save, refreshRecent: true)
            setRecent(SaveSummary(slot: SaveSlot.main, save: save))
        }
    }
}
