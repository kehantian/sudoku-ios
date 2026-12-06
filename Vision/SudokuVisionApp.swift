import SwiftUI
import SudokuCore

/// The visionOS app (PLAN-visionos). Phase 0 ("Probe", §10.2) is one window that proves the shared code
/// (`SudokuCore` and the 13 files of `App/`, §7.2) compiles, links and runs on visionOS. There is no board yet.
@main
@MainActor
struct SudokuVisionApp: App {
    @State private var app: AppModel

    init() {
        _app = State(initialValue: AppModel(config: VisionProbe.hermeticConfig()))
    }

    var body: some Scene {
        // The container the plan recommends for the board (§4.1, KT decision D3): a plain-style window, no glass
        // panel behind its content. The probe view draws its own slab and one bottom ornament, which answers V14
        // (do ornaments attach to a plain-style window) in the simulator screenshot.
        WindowGroup {
            ProbeView()
                .environment(app)
        }
        .windowStyle(.plain)
        .defaultSize(width: VisionProbe.sceneSide, height: VisionProbe.sceneSide)
    }
}

/// Phase 0 constants and the probe's storage rule.
enum VisionProbe {
    /// Default scene side and slab side in points (§4.2).
    static let sceneSide: CGFloat = 1020
    static let slabSide: CGFloat = 740

    /// The Phase 0 app never opens `Application Support/Sudoku/`: the classic-only rules of §7.4 (parking a killer
    /// save before `AppModel` is created) are not built yet, and `AppModel.init` migrates and may retire slot files.
    /// `isUITest` gives the model a fresh temporary directory (`FileStore.temporary()`), whatever the launch
    /// arguments are.
    static func hermeticConfig() -> UITestConfig {
        var config: UITestConfig = UITestConfig.fromProcess()
        config.isUITest = true
        return config
    }
}

/// Placeholder content, existing strings only (`S`): the app's name, the game the home hero would start
/// (「经典 · 简单 · 1」 on an empty store) and, in the bottom ornament, the four action labels of §8.
struct ProbeView: View {
    @Environment(AppModel.self) private var app: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Text(S.appTitle)
                .font(.extraLargeTitle)
                .accessibilityIdentifier("vision_probe_title")
            Text(S.heroLine(app.heroStartRequest()))
                .font(.title)
                .accessibilityIdentifier("vision_probe_next")
        }
        .frame(width: VisionProbe.slabSide, height: VisionProbe.slabSide)
        .glassBackgroundEffect()
        .ornament(attachmentAnchor: .scene(UnitPoint.bottom)) {
            HStack(spacing: 32) {
                Text(S.undo)
                Text(S.erase)
                Text(S.notes)
                Text(S.hint)
            }
            .font(.title3)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .glassBackgroundEffect()
            .accessibilityIdentifier("vision_probe_ornament")
        }
    }
}
