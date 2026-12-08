import Foundation
import SudokuCore

/// A classic level the hub can start.
struct VisionLevelRef: Equatable {
    let preset: Preset
    let level: Int
}

/// What the hub's one button does (`VisionPlayPolicy.decide`).
enum VisionPlayAction: Equatable {
    /// A game route is already on top of the path: it stays as it is, the board is only brought back.
    case keepOpen
    /// The level slot holds an unfinished classic level: it is resumed.
    case resume
    /// A classic level is started.
    case start(VisionLevelRef)
    /// Nothing the slice can play: every classic level is done. (Also the answer for a level slot holding a save
    /// that is not a classic level, which `VisionStorage.prepareStore` rules out before the model exists.)
    case nothing
}

/// What 「继续」 / 「开始」 continues or starts in the first slice (PLAN-visionos §11: classic levels only; infinite
/// play is not in the slice). The shared `AppModel.playMode(.classic)` is not used for this: it resumes the newest
/// classic save of any slot, an infinite one included, and starts the 简单 infinite stream once every level is done.
///
/// The policy only ever reads the level slot (`current.json`) and writes nothing itself. Saves the slice excludes
/// are never resumed, overwritten or deleted by it.
///
/// **A classic level is always on offer while one is unfinished.** That holds because of what the level slot can
/// hold once `VisionStorage.prepareStore` has run and the shared model has opened the store: a killer game and a
/// legacy random game were parked by rename, every other file that is not a save of the level slot was dropped
/// from the slot by the shared scan (renamed to `.unreadable` where the shared rule renames), and a store whose save could not be parked is not opened at all. What is
/// left is a classic level (resumed) or a free slot (the next level starts). During the session only the slice's
/// own classic levels are written to the slot. `decide` still refuses to start over a save it does not know: that
/// start would overwrite the save and record it as abandoned.
@MainActor
enum VisionPlayPolicy {
    /// The only kind of game the slice shows: a classic level.
    nonisolated static func isClassicLevel(_ request: GenerationRequest) -> Bool {
        guard request.mode == GameMode.classic else { return false }
        if case .level = request.source {
            return true
        }
        return false
    }

    /// S1b (learn-infinite plan §3.1.1): what the Vision board plays. A classic level, or a classic preset Infinite
    /// stream (简单 / 中等 / 困难 / 专家). Killer, custom difficulty and legacy random games stay excluded
    /// (KT decisions D-I1, D-I2).
    nonisolated static func isVisionPlayable(_ request: GenerationRequest) -> Bool {
        return isClassicLevel(request) || infinitePreset(of: request) != nil
    }

    /// The preset of a classic preset Infinite request; nil for anything else.
    nonisolated static func infinitePreset(of request: GenerationRequest) -> Preset? {
        guard request.mode == GameMode.classic, case .infinite = request.source else { return nil }
        return request.difficulty.preset
    }

    /// The preset whose classic Infinite stream owns the slot key `slot`; nil for the level slot and for every
    /// excluded slot (killer, custom).
    nonisolated static func infinitePreset(ofSlot slot: String) -> Preset? {
        for preset in Preset.allCases where visionInfiniteSlot(preset) == slot {
            return preset
        }
        return nil
    }

    /// The shared slot key of the classic stream of `preset` (`AppModel.infiniteSlot`).
    nonisolated static func visionInfiniteSlot(_ preset: Preset) -> String {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(preset),
                                                           source: SeedSource.infinite(1))
        return SaveSlot.key(for: request)
    }

    /// The four slot keys the Vision board may play Infinite games from, in preset order.
    nonisolated static var visionInfiniteSlots: [String] {
        return Preset.allCases.map { (preset: Preset) -> String in visionInfiniteSlot(preset) }
    }

    /// The decision, as a pure function:
    /// 1. a game route on top stays (a second tap while a game generates starts nothing);
    /// 2. an occupied level slot is resumed when it holds a classic level, and blocks everything otherwise
    ///    (starting a level would overwrite that save);
    /// 3. else the first unfinished classic level (`nextLevels` is in preset order);
    /// 4. else nothing.
    nonisolated static func decide(top: GameLaunch?, levelSlotOccupied: Bool, levelSlotRequest: GenerationRequest?,
                                   nextLevels: [VisionLevelRef]) -> VisionPlayAction {
        if top != nil {
            return VisionPlayAction.keepOpen
        }
        if levelSlotOccupied {
            if let request = levelSlotRequest, isClassicLevel(request) {
                return VisionPlayAction.resume
            }
            return VisionPlayAction.nothing
        }
        if let first = nextLevels.first {
            return VisionPlayAction.start(first)
        }
        return VisionPlayAction.nothing
    }

    /// The first unfinished classic level of each preset, in preset order (简单 first).
    static func nextLevels(_ app: AppModel) -> [VisionLevelRef] {
        var list: [VisionLevelRef] = []
        for preset in Preset.allCases {
            if let level = app.progress.nextLevel(mode: GameMode.classic, preset: preset) {
                list.append(VisionLevelRef(preset: preset, level: level))
            }
        }
        return list
    }

    /// The decision for `app` as it is now. Reads the level slot's file (and no other slot): actions only, never
    /// view bodies. With the guard of the prepared store (`storage`, production) the level slot is read from disk
    /// without following a link (S1a): a vacant slot starts the next level, an unfinished classic level in range is
    /// resumed, and anything else there (or a slot refused for this process, or an incomplete migration) offers
    /// nothing, so no start can overwrite it. Without a guard the shared cache decides, as before.
    static func action(for app: AppModel, storage: VisionSlotGuard? = nil) -> VisionPlayAction {
        let top: GameLaunch? = VisionNavigation.boardLaunch(app.path)
        if let slots = storage, top == nil {
            switch slots.levelSlot() {
            case .vacant:
                return decide(top: nil, levelSlotOccupied: false, levelSlotRequest: nil, nextLevels: nextLevels(app))
            case .resumable(let request):
                return decide(top: nil, levelSlotOccupied: true, levelSlotRequest: request,
                              nextLevels: nextLevels(app))
            case .unusable:
                return VisionPlayAction.nothing
            }
        }
        var request: GenerationRequest? = nil
        var occupied: Bool = false
        if top == nil && app.slotKeys.contains(SaveSlot.main) {
            request = app.loadSave(SaveSlot.main)?.request
            // An unreadable level slot was dropped by `loadSave` (the shared quarantine rule): it is free again.
            occupied = app.slotKeys.contains(SaveSlot.main)
        }
        return decide(top: top, levelSlotOccupied: occupied, levelSlotRequest: request, nextLevels: nextLevels(app))
    }

    /// The game `action` continues or starts, for the hub's line; nil when there is none to name.
    static func request(of action: VisionPlayAction, app: AppModel) -> GenerationRequest? {
        switch action {
        case .keepOpen:
            guard let launch = VisionNavigation.boardLaunch(app.path) else { return nil }
            switch launch {
            case .generate(let request):
                return request
            case .resume(let slot):
                return app.knownRequest(slot: slot)
            case .fixture:
                return nil
            }
        case .resume:
            return app.knownRequest(slot: SaveSlot.main)
        case .start(let ref):
            return AppModel.levelRequest(mode: GameMode.classic, preset: ref.preset, level: ref.level)
        case .nothing:
            return nil
        }
    }

    /// 「继续」 / 「开始」: applies the decision through the shared model's own navigation (`path`, `startLevel`) and
    /// returns it. After `.keepOpen`, `.resume` and `.start` a game route is on top of the path.
    /// With the prepared store's guard the decision comes from the disk (`action(for:storage:)`), and the board
    /// checks the same disk admission again at its final attach.
    @discardableResult
    static func play(_ app: AppModel, storage: VisionSlotGuard? = nil) -> VisionPlayAction {
        let action: VisionPlayAction = self.action(for: app, storage: storage)
        switch action {
        case .keepOpen, .nothing:
            break
        case .resume:
            app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        case .start(let ref):
            app.path = []
            app.startLevel(mode: GameMode.classic, preset: ref.preset, level: ref.level)
        }
        return action
    }
}
