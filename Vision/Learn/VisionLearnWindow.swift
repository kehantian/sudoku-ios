import SwiftUI
import SudokuCore

/// The Learn window's root (learn-infinite plan v2 §3.2.4, §4.3, KT decision D-L1): a navigation stack on the shared
/// `AppModel.learnPath` (a `@Bindable` projection) with the lesson list at its root and a lesson for each
/// `LessonLink`. Rows push with `NavigationLink(value:)`; Vision never calls `AppModel.openLesson`, which would also
/// switch the iOS tab.
///
/// Entry and reopening are deterministic: the hub's 「教学」 always goes through `VisionLearnLaunch.open`, which empties
/// `learnPath` before it opens or brings forward this window, so a normal open shows the list. The stack's own
/// disappearance also empties it (best effort: whether a closed window reports it is unverified, V7).
///
/// UI-test hooks (`-uitest*` launches only): `-vision-lesson <id>[:<card>]` opens one lesson card the first time this
/// root appears; `-vision-learn-return 1` (with `-uitest-tab learn`) runs the one-shot return probe: this root asks
/// the hub to go away, and once the hub reported its disappearance it runs the same guarded 「游戏」 action as the
/// toolbar button, with its own `openWindow`.
struct VisionLearnWindow: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// The window's content minimum (§4.3: one two-column layout from 960 × 740).
    static let minWidth: CGFloat = 960
    static let minHeight: CGFloat = 740
    static let defaultWidth: CGFloat = 960
    static let defaultHeight: CGFloat = 760

    var body: some View {
        @Bindable var learn: AppModel = app
        NavigationStack(path: $learn.learnPath) {
            VisionLearnListView()
                .navigationDestination(for: LessonLink.self) { (link: LessonLink) in
                    VisionLessonView(link: link)
                }
        }
        .frame(minWidth: VisionLearnWindow.minWidth, minHeight: VisionLearnWindow.minHeight)
        .onAppear {
            if let link = sessions.takeLaunchLesson(app: app) {
                app.learnPath = [link]
            }
            if sessions.beginLearnReturnProbe(app: app) {
                dismissHubForProbe()
            }
        }
        .onDisappear {
            // Secondary reset only (§3.2.4): the stack container, not the list, whose disappearance fires on every
            // push.
            app.learnPath = []
        }
        .onChange(of: sessions.learnReturnProbe) { _, phase in
            guard phase == VisionLearnReturnProbe.hubGone, sessions.takeLearnReturnStep() else { return }
            returnForProbe()
        }
    }

    /// Probe step 1: ask the hub window to go away, a moment after this window is up.
    private func dismissHubForProbe() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            dismissWindow(id: VisionScenes.hub)
        }
    }

    /// Probe step 2: the hub is gone; this still-mounted root runs the guarded return action with its real
    /// `openWindow`, a moment later. A refusal ends the probe without a marker.
    private func returnForProbe() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            let opened: Bool = VisionLearnLaunch.returnToHub(app: app, sessions: sessions) {
                openWindow(id: VisionScenes.hub)
            }
            if !opened {
                sessions.learnReturnRefused()
            }
        }
    }
}

/// How the Learn window is opened and how it hands back to the hub (§3.2.4).
@MainActor
enum VisionLearnLaunch {
    /// The file the hub writes into the app's temporary directory when it appears again after the probe's return.
    static let returnMarkerName: String = "vision-learn-return-ok"

    /// The hub's 「教学」 (and the `-uitest-tab learn` launch): the Learn stack starts on its list, then the window
    /// opens or comes forward (`open`).
    static func open(_ app: AppModel, open: () -> Void) {
        if !app.learnPath.isEmpty {
            app.learnPath = []
        }
        open()
    }

    /// The Learn window's 「游戏」: opens the singleton hub or brings it forward (`open`), keeping Learn open and the
    /// hub's path as it is, only while `VisionSessionStore.canReturnToHub` allows it (checked again here, whatever
    /// the button's state). True when it asked for the hub.
    @discardableResult
    static func returnToHub(app: AppModel, sessions: VisionSessionStore, open: () -> Void) -> Bool {
        guard sessions.canReturnToHub(app: app) else { return false }
        open()
        return true
    }

    /// Writes the probe's completion marker; true when it was written.
    @discardableResult
    static func writeReturnMarker(directory: URL = FileManager.default.temporaryDirectory) -> Bool {
        let url: URL = directory.appendingPathComponent(VisionLearnLaunch.returnMarkerName, isDirectory: false)
        do {
            try Data("ok\n".utf8).write(to: url, options: Data.WritingOptions.atomic)
            return true
        } catch {
            return false
        }
    }
}

/// The Learn window's toolbar button 「游戏」 (`S.tabPlay`, `learn_return_to_hub`), on the list and on every lesson:
/// it brings the hub back without closing Learn. Disabled while a board is owned, a game route waits, a board request
/// is pending or the board's dismissal gate is closed; the action checks again (`VisionLearnLaunch.returnToHub`).
struct VisionLearnReturnButton: ViewModifier {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(\.openWindow) private var openWindow: OpenWindowAction

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: ToolbarItemPlacement.topBarLeading) {
                    Button {
                        VisionLearnLaunch.returnToHub(app: app, sessions: sessions) {
                            openWindow(id: VisionScenes.hub)
                        }
                    } label: {
                        Text(S.tabPlay)
                    }
                    .disabled(!sessions.canReturnToHub(app: app))
                    .accessibilityIdentifier("learn_return_to_hub")
                }
            }
    }
}

extension View {
    /// The Learn window's 「游戏」 return button (`VisionLearnReturnButton`).
    func visionLearnReturnButton() -> some View {
        return modifier(VisionLearnReturnButton())
    }
}
