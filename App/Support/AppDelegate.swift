import UIKit

/// Application delegate (APP-14, PLAN-shortcuts D4), installed with `@UIApplicationDelegateAdaptor` in `SudokuApp`.
/// Its only job is to give the SwiftUI scene a `SceneDelegate`, which receives the home-screen quick actions.
/// SwiftUI still creates and owns the window; nothing here touches the window, the launch arguments or the UI-test
/// configuration.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default Configuration",
                                                 sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Receives quick actions: on a cold launch iOS passes the item in the connection options (and does not call
/// `performActionFor`); on a warm launch it calls `windowScene(_:performActionFor:completionHandler:)`. Both hand
/// the action to `QuickActionInbox.shared`, which `RootView` drains. Creates no window.
@MainActor
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            QuickActionInbox.shared.receive(item)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let handled: Bool = QuickActionInbox.shared.receive(shortcutItem)
        completionHandler(handled)
    }
}
