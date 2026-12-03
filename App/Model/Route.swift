import Foundation
import SudokuCore

/// Tabs of the root `TabView` (PLAN-tabbar §1.3, PLAN-e4 §3.1), in bar order. Raw values are the `-uitest-tab`
/// argument values.
enum AppTab: String, Hashable, CaseIterable {
    case play
    case history
    case learn
    case more
}

/// A lesson opened on a card (0-based): navigation value of the 「教学」 stack (PLAN-e4 §3.1).
struct LessonLink: Hashable {
    let lesson: LessonID
    let card: Int
}

/// The item of the explain lesson sheet (teach E4b, `GameContent`).
extension LessonLink: Identifiable {
    var id: String {
        return lesson.rawValue + "-" + String(card)
    }
}

/// Navigation stack values.
enum Route: Hashable {
    case levels(GameMode, Preset)
    /// Infinite picker of one mode (PLAN-v2 §3.1).
    case infinite(GameMode)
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
