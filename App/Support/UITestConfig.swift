import SwiftUI
import SudokuCore

/// Launch arguments understood by the app (PLAN 4.2):
/// `-uitest 1`, `-uitest-appearance light|dark`, `-uitest-seed <UInt64>`, `-uitest-progress 1|far`, `-uitest-fixture <name>`,
/// since v0.2 (PLAN-v2 §9.2) `-uitest-save 1`, `-uitest-infinite 1`, `-uitest-errors off`,
/// since the tab bar (PLAN-tabbar §6.1) `-uitest-tab play|history|learn|more`, `-uitest-history 1`, `-uitest-record 1`,
/// since teach E3 (PLAN-teach §6.2) `-uitest-explain open|<Technique raw value>`, since teach E4b (PLAN-e4 §8.3)
/// `-uitest-clock run`, since APP-11 (PLAN-app11 §2.6) `-uitest-animations on` and `-uitest-nav-probe on`, and since
/// teach E4c (PLAN-e4 §9.1) `-uitest-motion 1`, since the APP-7 review fixes `-uitest-lang-probe on`, and since APP-18
/// (PLAN-idle-hint §2.2) `-uitest-idle-hint <seconds>`, and since Y3c `-uitest-home-probe on` and
/// `-uitest-home-title hidden`.
struct UITestConfig {
    /// Any `-uitest*` argument present: hermetic storage, animations off (unless `-uitest-animations on`).
    var isUITest: Bool = false
    var colorScheme: ColorScheme? = nil
    var seed: UInt64? = nil
    var seedProgress: Bool = false
    /// `-uitest-progress far` (polish P4, A8): the next classic 简单 level is 141 (`ProgressStore.seedFarForUITests`).
    var seedFarProgress: Bool = false
    var fixture: String? = nil
    /// `-uitest-save 1`: a main-slot save (classic 简单 level 12, `classic-progress` state, 312 s).
    var seedSave: Bool = false
    /// `-uitest-infinite 1`: seeded infinite stats/cursors plus an in-progress classic 中等 slot (index 4).
    var seedInfinite: Bool = false
    /// `-uitest-errors off`: settings `highlightErrors = false`.
    var errorsOff: Bool = false
    /// `-uitest-tab play|history|learn|more`: the tab selected at launch (ignored with `-uitest-fixture`).
    var initialTab: AppTab? = nil
    /// `-uitest-history 1`: 8 seeded history records, all before today (`HistoryStore.seedForUITests`).
    var seedHistory: Bool = false
    /// `-uitest-record 1`: fixture games are built with `persists: true` (they save, record progress and write
    /// history like a real game; storage is hermetic).
    var recordFixtures: Bool = false
    /// `-uitest-explain open|<Technique raw value>`: after a fixture loads, open explain mode as 提示 does
    /// ("open"), or on the first card whose step uses that technique (`ExplainModel.focus`, APP-19; else as "open").
    var explain: String? = nil
    /// `-uitest-clock run`: fixture games are built with `frozenClock: false`, so their clock runs, and the game
    /// screen and the lesson sheet show the hidden clock probes `uitest_clock_probe` / `uitest_clock_probe_sheet`
    /// (`ClockProbe`; the lesson-sheet pause check of `test17`).
    var runClock: Bool = false
    /// `-uitest-animations on`: UIView animations stay enabled in UI-test mode (default: off, as before). Only the
    /// tab-bar pop test (`test18_TabBarPop`) uses it, so the push / pop transitions really run.
    var animationsOn: Bool = false
    /// `-uitest-nav-probe on`: the roots of the 「游戏」 and 「教学」 stacks carry the hidden pop probes
    /// `uitest_nav_probe_play` / `uitest_nav_probe_learn` (`NavPopProbe`, `App/Support/UITestNavProbe.swift`).
    /// Never built otherwise.
    var navProbe: Bool = false
    /// `-uitest-motion 1`: lesson figures take the time path (they animate) in UI-test mode; without it every
    /// `-uitest` run shows the frozen final frame (PLAN-e4 §9.1). Since APP-8 the victory screen also plays its
    /// sequence with it (otherwise the still final frame), and builds the hidden victory probe `uitest_victory_probe`
    /// with the board-frame sensor (`VictoryHost.probe`, APP-8 review fixes). Used by `test19_LessonFigures` launch 1
    /// and `test20_VictoryRecordAndMotion` launch 1. Improvement slice I1: it also opens the board micro-motion
    /// (`BoardMotion.isOn`: digits land, fills glide, the pad's counts roll, a generated board fades in).
    var motion: Bool = false
    /// `-uitest-lang-probe on`: the 「游戏」 stack carries the hidden language probe `uitest_lang_probe`
    /// (`UITestLanguageProbe`: the first preferred language `L10n` received and the language shown). Only the nl-NL
    /// launch of `test30_LanguageEnglish` uses it (APP-7 review fixes). Never built otherwise.
    var languageProbe: Bool = false
    /// `-uitest-idle-hint <seconds>` (APP-18): the idle hint's delay in UI tests (they use 3). Without it the idle hint
    /// is off in UI-test mode (`IdleHintGate`), so no other screenshot can show it. nil for a missing, unreadable,
    /// negative, non-finite or over-an-hour value (`isValidIdleHintSeconds`).
    var idleHintSeconds: Double? = nil
    /// `-uitest-home-probe on` (Y3c): `HomeView` carries the hidden home layout probe `uitest_home_probe`
    /// (`HomeProbeLabel`, `App/Support/UITestHomeProbe.swift`: viewport, metrics, latch and its event trace). Used by
    /// `test18_TabBarPop` and `test24_HomeLayoutProbe`. Never built otherwise.
    var homeProbe: Bool = false
    /// `-uitest-home-title hidden` (Y3c): the home has no navigation bar (the pre-F1a chrome), so `test24` measures the
    /// title-bar allowance directly (`homeTitleProbe(hidden:)`). Never applied otherwise.
    var homeTitleHidden: Bool = false

    /// The technique of `-uitest-explain`, nil for "open" or an unknown name.
    var explainFocus: Technique? {
        guard let name = explain else { return nil }
        return Technique(rawValue: name)
    }

    init() {}

    init(arguments args: [String]) {
        isUITest = args.contains(where: { $0.hasPrefix("-uitest") })
        if let value = UITestConfig.value(after: "-uitest-appearance", in: args) {
            if value == "dark" {
                colorScheme = .dark
            } else if value == "light" {
                colorScheme = .light
            }
        }
        if let value = UITestConfig.value(after: "-uitest-seed", in: args) {
            seed = UInt64(value)
        }
        if let value = UITestConfig.value(after: "-uitest-progress", in: args) {
            seedProgress = value == "1" || value == "YES" || value == "true"
            seedFarProgress = value == "far"
        }
        if let value = UITestConfig.value(after: "-uitest-fixture", in: args), !value.isEmpty {
            fixture = value
        }
        if let value = UITestConfig.value(after: "-uitest-save", in: args) {
            seedSave = UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-infinite", in: args) {
            seedInfinite = UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-errors", in: args) {
            errorsOff = value == "off" || value == "0" || value == "NO" || value == "false"
        }
        if let value = UITestConfig.value(after: "-uitest-tab", in: args) {
            initialTab = AppTab(rawValue: value)
        }
        if let value = UITestConfig.value(after: "-uitest-history", in: args) {
            seedHistory = UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-record", in: args) {
            recordFixtures = UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-explain", in: args), !value.isEmpty {
            explain = value
        }
        if let value = UITestConfig.value(after: "-uitest-clock", in: args) {
            runClock = value == "run"
        }
        if let value = UITestConfig.value(after: "-uitest-animations", in: args) {
            animationsOn = value == "on" || UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-nav-probe", in: args) {
            navProbe = value == "on" || UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-motion", in: args) {
            motion = value == "on" || UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-lang-probe", in: args) {
            languageProbe = value == "on" || UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-home-probe", in: args) {
            homeProbe = value == "on" || UITestConfig.isOn(value)
        }
        if let value = UITestConfig.value(after: "-uitest-home-title", in: args) {
            homeTitleHidden = value == "hidden"
        }
        if let value = UITestConfig.value(after: "-uitest-idle-hint", in: args), let seconds = Double(value),
           UITestConfig.isValidIdleHintSeconds(seconds) {
            idleHintSeconds = seconds
        }
    }

    /// The largest `-uitest-idle-hint` delay accepted (an hour).
    static let maxIdleHintSeconds: Double = 3600

    /// A `-uitest-idle-hint` delay the countdown's sleep can represent: finite and within 0...`maxIdleHintSeconds`
    /// (APP-18 re-review 2 F2: `inf`, `nan` or a huge value could trap in `Duration.seconds`).
    static func isValidIdleHintSeconds(_ seconds: Double) -> Bool {
        return seconds.isFinite && seconds >= 0 && seconds <= UITestConfig.maxIdleHintSeconds
    }

    private static func isOn(_ value: String) -> Bool {
        return value == "1" || value == "YES" || value == "true"
    }

    static func fromProcess() -> UITestConfig {
        return UITestConfig(arguments: ProcessInfo.processInfo.arguments)
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
