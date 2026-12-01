import Foundation
import SudokuCore

/// Navigation stack values.
enum Route: Hashable {
    case levels(GameMode, Preset)
    case game(GameLaunch)
}

/// How a game screen obtains its game.
enum GameLaunch: Hashable {
    /// Level game or infinite puzzle generated off the main thread.
    case generate(GenerationRequest)
    /// The in-progress game of a save slot (`SaveSlot` key: "main" or "inf-<mode>-<difficulty>").
    case resume(String)
    /// Deterministic UI-test fixture (frozen clock).
    case fixture(String)
}
