import Foundation
import SudokuCore

/// Navigation stack values.
enum Route: Hashable {
    case levels(GameMode, Preset)
    case game(GameLaunch)
}

/// How a game screen obtains its game.
enum GameLaunch: Hashable {
    /// Level, random or custom game generated off the main thread.
    case generate(GenerationRequest)
    /// The saved game (`AppModel.savedGame`).
    case resume
    /// Deterministic UI-test fixture (frozen clock).
    case fixture(String)
}
