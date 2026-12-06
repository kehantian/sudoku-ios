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
    /// Nothing the slice can play: every classic level is done, or the level slot holds a save the slice excludes.
    case nothing
}

/// What 「继续」 / 「开始」 continues or starts in the first slice (PLAN-visionos §11: classic levels only; infinite
/// play is not in the slice). The shared `AppModel.playMode(.classic)` is not used for this: it resumes the newest
/// classic save of any slot, an infinite one included, and starts the 简单 infinite stream once every level is done.
///
/// The policy only ever reads the level slot (`current.json`) and writes nothing itself. Saves the slice excludes
/// (infinite saves, a legacy random game in the level slot) are never resumed, overwritten or deleted by it.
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
    /// view bodies.
    static func action(for app: AppModel) -> VisionPlayAction {
        let top: GameLaunch? = VisionNavigation.boardLaunch(app.path)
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
    @discardableResult
    static func play(_ app: AppModel) -> VisionPlayAction {
        let action: VisionPlayAction = self.action(for: app)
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
