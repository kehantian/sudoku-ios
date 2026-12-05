import SwiftUI
import SudokuCore

/// 「更多」 tab (PLAN-tabbar §2.4): the settings (错误提示, 自动提示 since APP-18, 计时, 触感反馈, 外观) in one form section,
/// then 「隐私政策」 and 「技术支持」, which open the website in the system browser (`SupportLinks`), and a
/// centred version caption read from the bundle under them. Every control writes through `app.settings`
/// immediately. Easter egg: seven taps on the version caption, each within `eggTapWindow` of the previous one,
/// show a small glass card (`more_egg`) until it is tapped. Nothing is persisted.
struct MoreView: View {
    @Environment(AppModel.self) private var app
    /// Width of the screen, for the iPad column (`RegularColumnMargins`).
    @State private var width: CGFloat = 0
    @State private var versionTaps: Int = 0
    @State private var lastVersionTap: Date? = nil
    @State private var showsEgg: Bool = false

    static let eggTapCount: Int = 7
    /// Longest pause between two taps of the sequence (seconds); a longer one starts counting again.
    static let eggTapWindow: TimeInterval = 2

    var body: some View {
        form
            .modifier(RegularColumnMargins(width: width))
            .scrollContentBackground(.hidden)
            .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.size.width
            }, action: { (newValue: CGFloat) in
                width = newValue
            })
            .overlay {
                if showsEgg {
                    eggCard
                        .transition(AnyTransition.scale(scale: 0.8).combined(with: AnyTransition.opacity))
                }
            }
            .navigationTitle(S.more)
            .navigationBarTitleDisplayMode(.large)
    }

    private var form: some View {
        Form {
            Section {
                toggleRow(icon: "exclamationmark.triangle", title: S.errorHighlight, isOn: errorsBinding,
                          identifier: "settings_errors")
                toggleRow(icon: "lightbulb", title: S.idleHintSetting, isOn: idleHintBinding,
                          identifier: "settings_idle_hint")
                toggleRow(icon: "timer", title: S.showTimer, isOn: timerBinding, identifier: "settings_timer")
                toggleRow(icon: "hand.tap", title: S.haptics, isOn: hapticsBinding, identifier: "settings_haptics")
                appearanceRow
            }
            Section {
                linkRow(icon: "hand.raised", title: S.privacyPolicy,
                        destination: SupportLinks.privacyURL(language: L10n.language), identifier: "settings_privacy")
                linkRow(icon: "questionmark.circle", title: S.support,
                        destination: SupportLinks.supportURL(language: L10n.language), identifier: "settings_support")
            } footer: {
                versionLine
            }
        }
    }

    // MARK: - Rows

    private func rowIcon(_ name: String) -> some View {
        return Image(systemName: name)
            .font(.body)
            .foregroundStyle(Color.accentColor)
            .frame(width: 28)
            .accessibilityHidden(true)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>, identifier: String) -> some View {
        return Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                rowIcon(icon)
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityIdentifier(identifier)
    }

    /// Title-only row that opens `destination` in the system browser (SwiftUI `Link`; no in-app web view).
    private func linkRow(icon: String, title: String, destination: URL, identifier: String) -> some View {
        return Link(destination: destination) {
            HStack(spacing: 12) {
                rowIcon(icon)
                Text(title)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private var appearanceRow: some View {
        HStack(spacing: 12) {
            rowIcon("circle.lefthalf.filled")
            Text(S.appearance)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Picker(S.appearance, selection: appearanceBinding) {
                Text(S.appearanceAuto).tag(0)
                Text(S.appearanceLight).tag(1)
                Text(S.appearanceDark).tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("settings_appearance")
        }
    }

    // MARK: - Version caption and easter egg

    private var versionLine: some View {
        Text(MoreView.versionText())
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Color.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                versionTapped()
            }
            .accessibilityIdentifier("more_version")
    }

    /// "数独 <CFBundleShortVersionString> (<CFBundleVersion>)", e.g. "数独 0.3.0 (3)".
    static func versionText() -> String {
        let info: [String: Any] = Bundle.main.infoDictionary ?? [:]
        let version: String = (info["CFBundleShortVersionString"] as? String) ?? "?"
        let build: String = (info["CFBundleVersion"] as? String) ?? "?"
        return S.versionCaption(version: version, build: build)
    }

    private func versionTapped() {
        let now: Date = Date()
        if let last = lastVersionTap, now.timeIntervalSince(last) > MoreView.eggTapWindow {
            versionTaps = 0
        }
        lastVersionTap = now
        versionTaps += 1
        if versionTaps >= MoreView.eggTapCount {
            versionTaps = 0
            lastVersionTap = nil
            withAnimation {
                showsEgg = true
            }
        }
    }

    /// Small glass card in the middle of the screen; a tap hides it again.
    private var eggCard: some View {
        Button {
            withAnimation {
                showsEgg = false
            }
        } label: {
            Text(S.moreEgg)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 32)
                .padding(.vertical, 20)
                .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 24, tint: nil, interactive: true)
        .accessibilityIdentifier("more_egg")
    }

    // MARK: - Bindings

    private var errorsBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.highlightErrors },
            set: { value in app.settings.setHighlightErrors(value) }
        )
    }

    private var idleHintBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.idleHint },
            set: { value in app.settings.setIdleHint(value) }
        )
    }

    private var timerBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.showTimer },
            set: { value in app.settings.setShowTimer(value) }
        )
    }

    private var hapticsBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.haptics },
            set: { value in app.settings.setHaptics(value) }
        )
    }

    /// Segmented picker tags are plain `Int`s (PLAN-v2 §1.3): 0 自动, 1 浅色, 2 深色.
    private var appearanceBinding: Binding<Int> {
        return Binding<Int>(
            get: { MoreView.pickerTag(for: app.settings.appearance) },
            set: { value in app.settings.setAppearance(MoreView.appearance(forTag: value)) }
        )
    }

    static func pickerTag(for appearance: AppearanceSetting) -> Int {
        switch appearance {
        case .system:
            return 0
        case .light:
            return 1
        case .dark:
            return 2
        }
    }

    static func appearance(forTag tag: Int) -> AppearanceSetting {
        if tag == 1 {
            return AppearanceSetting.light
        }
        if tag == 2 {
            return AppearanceSetting.dark
        }
        return AppearanceSetting.system
    }
}

/// iPad (width >= 700): the scroll content of a list or form sits in the same centred column as home and the
/// infinite picker (`Theme.regularColumnWidth`). Compact widths keep the system margins.
struct RegularColumnMargins: ViewModifier {
    let width: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if width >= 700 {
            let margin: CGFloat = max(0, (width - Theme.regularColumnWidth(width)) / 2)
            content.contentMargins(.horizontal, margin, for: .scrollContent)
        } else {
            content
        }
    }
}
