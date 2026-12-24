import SwiftUI
import UIKit
import SudokuCore

// Zoom transitions (polish P11, B10; KT's decision D4 = B): 自定义, 分享 and 「教学 ›」 grow out of the tile, button or chip
// that opened them and go back into it, and so does a game opened from the home card or from a level tile. Every other
// screen keeps the system's slide.
//
// `RootView` puts one namespace into the environment of the 「游戏」 stack. A source marks itself with `zoomSource`, the
// root view of the sheet or screen with `zoomDestination`. Without a namespace (`ZoomMotion`, views on their own in
// tests) both do nothing.

/// Something a screen grows out of.
enum ZoomSource: Hashable {
    /// The home's 「继续」 / 「开始」 card, for the game.
    case homeCard
    /// The tile of a level in the level list, for the game.
    case level(Int)
    /// 自定义 on the home and in the 无限 picker, for the 自定义 sheet.
    case homeCustom
    case infiniteCustom
    /// 「分享」 on the victory screen, for the share page.
    case share
    /// 「教学 ›」 in 讲解, for the lesson.
    case lesson

    /// The one place to give a screen the system's own transition back, should a zoom misbehave on some iOS: return
    /// false for its case.
    var isEnabled: Bool {
        switch self {
        case .homeCard, .level:
            return true
        case .homeCustom, .infiniteCustom, .share, .lesson:
            return true
        }
    }

    /// What the game screen of `launch` grew out of; nil = it slides. After 下一关 on the victory screen of a level opened
    /// from its tile it is the tile of the new level. That tile may be too far down for the lazy grid to have made it:
    /// the system then zooms on its own, without a source.
    static func game(_ launch: GameLaunch, openedFrom opener: GameOpener?) -> ZoomSource? {
        switch opener {
        case .homeCard:
            return ZoomSource.homeCard
        case .levelTile:
            guard case .generate(let request) = launch, case .level(let level) = request.source else { return nil }
            return ZoomSource.level(level)
        case nil:
            return nil
        }
    }
}

/// Whether the app zooms at all. In UI tests only where the transitions really run (`-uitest-animations on`): there
/// UIKit animates, everywhere else a screen is there at once, as before. With Reduce Motion a game screen slides
/// (`RouteView`), and a sheet does what the system does.
enum ZoomMotion {
    static func isOn(_ config: UITestConfig) -> Bool {
        return !config.isUITest || config.animationsOn
    }
}

extension EnvironmentValues {
    /// The namespace of the zoom transitions of this window; nil = no zooms.
    @Entry var zoomNamespace: Namespace.ID? = nil
}

/// The body of `View.zoomSource`.
private struct ZoomSourceModifier: ViewModifier {
    let source: ZoomSource
    let cornerRadius: CGFloat

    @Environment(\.zoomNamespace) private var namespace: Namespace.ID?

    func body(content: Content) -> some View {
        content.background {
            if let space = namespace, source.isEnabled {
                // Not `Color.clear`, so that there is something to match; at this opacity it draws nothing.
                Color.primary.opacity(0.001)
                    .matchedTransitionSource(id: source, in: space) {
                        (style: EmptyMatchedTransitionSourceConfiguration) in
                        style.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    }
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The body of `View.zoomDestination`.
private struct ZoomDestinationModifier: ViewModifier {
    let source: ZoomSource?

    @Environment(\.zoomNamespace) private var namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let from = source, from.isEnabled, let space = namespace {
            content.navigationTransition(.zoom(sourceID: from, in: space))
        } else {
            content
        }
    }
}

extension View {
    /// Marks this view as what `source` zooms out of. The source is an unseen rectangle of the view's size and corners
    /// behind it, not the view itself. The system hides a source while its screen is open, and on iOS 26 it can forget
    /// to show it again after an interrupted swipe back (reported for 26.0 to 26.4): that would cost the home its card.
    /// Nor does the system then have to copy Liquid Glass out of its `GlassGroup`.
    func zoomSource(_ source: ZoomSource, cornerRadius: CGFloat) -> some View {
        return self.modifier(ZoomSourceModifier(source: source, cornerRadius: cornerRadius))
    }

    /// Lets this screen or sheet grow out of `source`; nil = the system's own transition. It goes on the root view,
    /// outside every container. `source` must not change between nil and a value while the screen is there.
    func zoomDestination(_ source: ZoomSource?) -> some View {
        return self.modifier(ZoomDestinationModifier(source: source))
    }
}

// MARK: - Leaving a zoomed game

/// The gestures by which a zoomed screen can be dismissed. The swipe from the edge stays, as on every pushed screen.
/// The swipe down and the pinch are for pictures and pages: on a game screen, which does not scroll, a drag down over
/// the board or the keys would pull the game away.
///
/// SwiftUI has no switch for them (`interactiveDismissDisabled` is for sheets), so they are found by the names UIKit
/// gives them. If a later iOS renames them, they simply work again and nothing else changes; `ZoomTransitionTests`
/// tells.
enum ZoomGestures {
    static let prefix: String = "com.apple.UIKit.ZoomInteractiveDismiss"
    static let edgeSwipe: String = prefix + "LeadingEdgePan"
    static let switchedOff: Set<String> = [prefix + "SwipeDown", prefix + "Pinch"]

    static func isSwitchedOff(_ name: String?) -> Bool {
        guard let name = name else { return false }
        return switchedOff.contains(name)
    }
}

/// Switches off `ZoomGestures.switchedOff` on the screen it is a background of.
struct ZoomGestureGuard: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        return Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
    }

    final class Controller: UIViewController {
        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            switchOff()
        }

        /// Once more when the screen is in: the zoom may add its gestures after it has started.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            switchOff()
        }

        /// The gestures belong to a view further up.
        private func switchOff() {
            var next: UIView? = view
            while let current = next {
                for gesture in current.gestureRecognizers ?? [] where ZoomGestures.isSwitchedOff(gesture.name) {
                    gesture.isEnabled = false
                }
                next = current.superview
            }
        }
    }
}
