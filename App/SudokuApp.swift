import SwiftUI
import UIKit
import SudokuCore

@main
@MainActor
struct SudokuApp: App {
    private let colorScheme: ColorScheme?

    init() {
        let args = ProcessInfo.processInfo.arguments
        colorScheme = SudokuApp.parseAppearance(args)
        if args.contains(where: { $0.hasPrefix("-uitest") }) {
            UIView.setAnimationsEnabled(false)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(colorScheme)
        }
    }

    /// `-uitest-appearance light|dark` forces the colour scheme (UI tests / screenshots).
    private static func parseAppearance(_ args: [String]) -> ColorScheme? {
        guard let i = args.firstIndex(of: "-uitest-appearance"), i + 1 < args.count else { return nil }
        switch args[i + 1] {
        case "dark":
            return .dark
        case "light":
            return .light
        default:
            return nil
        }
    }
}

/// Batch-1 skeleton screen: exercises every glass wrapper so CI compile-checks the APIs.
struct RootView: View {
    @Namespace private var glassNamespace
    @State private var killerSelected: Bool = false
    @State private var showsChip: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                background
                content
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsChip.toggle()
                    } label: {
                        Image(systemName: "dice")
                    }
                    .accessibilityLabel("随机新游戏")
                    .accessibilityIdentifier("smoke_toolbar")
                }
            }
        }
    }

    private var background: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.clear],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var content: some View {
        VStack(spacing: 24) {
            Text("数独")
                .font(.largeTitle.weight(.bold))
                .accessibilityIdentifier("home_title")
                .accessibilityValue(SeedDerivation.version)
            modeSwitch
            Button {
                showsChip.toggle()
            } label: {
                Text("新游戏")
                    .frame(maxWidth: .infinity)
            }
            .secondaryGlassButton()
            .accessibilityIdentifier("smoke_glass")
            Button {
                showsChip.toggle()
            } label: {
                Text("继续")
                    .frame(maxWidth: .infinity)
            }
            .primaryGlassButton()
            .accessibilityIdentifier("smoke_prominent")
            HStack(spacing: 8) {
                ProgressView()
                Text("生成中")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassSurface()
            Text("00:00")
                .font(.body.monospacedDigit())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassSurface(cornerRadius: 10)
                .opacity(showsChip ? 1 : 0.6)
        }
        .padding(24)
        .frame(maxWidth: 520)
    }

    private var modeSwitch: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                modeButton(title: "经典", id: "mode_classic", isKiller: false)
                modeButton(title: "杀手数独", id: "mode_killer", isKiller: true)
            }
        }
    }

    private func modeButton(title: String, id: String, isKiller: Bool) -> some View {
        Button {
            withAnimation {
                killerSelected = isKiller
            }
        } label: {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .glassControl(selected: killerSelected == isKiller)
                .glassMorphID(id, in: glassNamespace)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
