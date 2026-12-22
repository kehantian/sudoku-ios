import UIKit
import Observation
import SudokuCore

/// Home-screen quick actions (APP-14, PLAN-shortcuts §2): the long press on the app icon. The raw value is the
/// `UIApplicationShortcutItem.type`.
enum QuickAction: String, CaseIterable {
    /// 「继续游戏」: the most recent save (only listed while one exists).
    case resume = "com.kehantian.sudoku.continue"
    /// 「经典数独」 / 「杀手数独」 / 「雷区数独」: that mode's unfinished game, else a new one (`AppModel.playMode`).
    case classic = "com.kehantian.sudoku.classic"
    case killer = "com.kehantian.sudoku.killer"
    case minefield = "com.kehantian.sudoku.minefield"
    /// 「教学」: the 教学 tab (only listed without a save, K-M10).
    case learn = "com.kehantian.sudoku.learn"

    /// The action of a shortcut item type; nil for any other type (e.g. an item of an older build).
    static func from(type: String) -> QuickAction? {
        return QuickAction(rawValue: type)
    }
}

/// The dynamic items (PLAN-shortcuts D2: no static Info.plist items, titles through `L10n` in the app's language).
/// Array order = menu order; the first item sits nearest the icon.
@MainActor
enum QuickActionCatalog {
    /// Four items, all the home screen shows (K-M10). With a save: 继续 (subtitle = the home hero line, e.g.
    /// 「经典 · 简单 · 12」), 经典, 杀手, 雷区. Without one: 经典, 杀手, 雷区, 教学.
    static func items(recent: SaveSummary?) -> [UIApplicationShortcutItem] {
        var items: [UIApplicationShortcutItem] = []
        if let summary = recent {
            items.append(item(QuickAction.resume, title: S.shortcutContinue, subtitle: S.heroLine(summary.request)))
        }
        items.append(item(QuickAction.classic, title: S.shortcutClassic, subtitle: nil))
        items.append(item(QuickAction.killer, title: S.shortcutKiller, subtitle: nil))
        items.append(item(QuickAction.minefield, title: S.shortcutMinefield, subtitle: nil))
        if recent == nil {
            items.append(item(QuickAction.learn, title: S.tabLearn, subtitle: nil))
        }
        return items
    }

    /// The SF Symbol of an action's icon (`UIApplicationShortcutIcon` does not expose its name, so tests read it here).
    static func symbol(for action: QuickAction) -> String {
        switch action {
        case .resume:
            return "play.fill"
        case .classic:
            return "square.grid.3x3"
        case .killer:
            return "square.dashed"
        case .minefield:
            return "circle.grid.3x3.fill"
        case .learn:
            return "book"
        }
    }

    /// Changes exactly when `items(recent:)` would change: with or without a save, and the save's hero line.
    /// Ordinary moves do not change `recent` (`AppModel.storeSave`), so they never republish.
    static func signature(_ recent: SaveSummary?) -> String {
        guard let summary = recent else { return "-" }
        return "+" + summary.slot + "|" + S.heroLine(summary.request)
    }

    /// The action of a shortcut item (nil for unknown types).
    static func action(for item: UIApplicationShortcutItem) -> QuickAction? {
        return QuickAction.from(type: item.type)
    }

    /// Publishes the items for the home screen.
    static func publish(recent: SaveSummary?) {
        UIApplication.shared.shortcutItems = items(recent: recent)
    }

    private static func item(_ action: QuickAction, title: String, subtitle: String?) -> UIApplicationShortcutItem {
        return UIApplicationShortcutItem(type: action.rawValue, localizedTitle: title, localizedSubtitle: subtitle,
                                         icon: UIApplicationShortcutIcon(systemImageName: symbol(for: action)),
                                         userInfo: nil)
    }
}

/// Hand-over from the scene delegate (cold and warm launch) to SwiftUI: `RootView` performs `pending` on the
/// `AppModel` and clears it (PLAN-shortcuts D4).
@MainActor
@Observable
final class QuickActionInbox {
    static let shared: QuickActionInbox = QuickActionInbox()

    var pending: QuickAction? = nil

    /// Stores the action of `item`; false for an unknown type.
    @discardableResult
    func receive(_ item: UIApplicationShortcutItem) -> Bool {
        guard let action = QuickActionCatalog.action(for: item) else { return false }
        pending = action
        return true
    }
}
