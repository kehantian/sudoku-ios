import SwiftUI
import SudokuCore

/// Settings (PLAN-v2 §4.1), opened from the home gear: 错误提示, 计时, 触感反馈, 外观.
/// Plain rows on the system sheet; every control writes through `app.settings` immediately.
/// The sheet sizes itself to its content (B7 polish): the content's measured height becomes its only detent, so the
/// partial sheet is not half empty. On iPad (form sheet) the system ignores or honours it; either is fine.
/// The rows stay inside a ScrollView, so a too-small height (large Dynamic Type) scrolls instead of clipping.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    /// Measured height of the content (paddings included); the estimate is used until the first measurement.
    @State private var contentHeight: CGFloat = SettingsSheet.estimatedHeight

    /// Title (about 28) + 12 + four 52-pt rows + three hairlines + paddings 28 / 20.
    static let estimatedHeight: CGFloat = 300

    private var fittedHeight: CGFloat {
        return min(max(contentHeight.rounded(.up), 200), 720)
    }

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                    return proxy.size.height
                }, action: { (newValue: CGFloat) in
                    contentHeight = newValue
                })
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([PresentationDetent.height(fittedHeight)])
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(S.settings)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings_title")
                .padding(.bottom, 12)
            toggleRow(icon: "exclamationmark.triangle", title: S.errorHighlight, isOn: errorsBinding,
                      identifier: "settings_errors")
            Divider()
            toggleRow(icon: "timer", title: S.showTimer, isOn: timerBinding, identifier: "settings_timer")
            Divider()
            toggleRow(icon: "hand.tap", title: S.haptics, isOn: hapticsBinding, identifier: "settings_haptics")
            Divider()
            appearanceRow
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 20)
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
        .frame(minHeight: 52)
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
        .frame(minHeight: 52)
    }

    // MARK: - Bindings

    private var errorsBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.highlightErrors },
            set: { value in app.settings.setHighlightErrors(value) }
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
            get: { SettingsSheet.pickerTag(for: app.settings.appearance) },
            set: { value in app.settings.setAppearance(SettingsSheet.appearance(forTag: value)) }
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
