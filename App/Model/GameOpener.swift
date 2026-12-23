import Foundation

/// What the player tapped to open the game on top of the 「游戏」 stack (polish P11, B10; KT's decision D4 = B). The iOS
/// app lets the game screen grow out of it and go back into it (`ZoomSource`). A game opened in any other way (下一关
/// under the level list, 无限, 自定义, a quick action, a UI-test fixture) has none and slides in as before.
enum GameOpener: Equatable {
    /// The home's 「继续」 / 「开始」 card.
    case homeCard
    /// A tile of the level list. The game's own level says which one, so 下一关 on the victory screen moves on to the
    /// next tile.
    case levelTile
}
