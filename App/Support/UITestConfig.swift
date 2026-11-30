import SwiftUI

/// Launch arguments understood by the app (PLAN 4.2):
/// `-uitest 1`, `-uitest-appearance light|dark`, `-uitest-seed <UInt64>`, `-uitest-progress 1`, `-uitest-fixture <name>`.
struct UITestConfig {
    /// Any `-uitest*` argument present: hermetic storage, animations off.
    var isUITest: Bool = false
    var colorScheme: ColorScheme? = nil
    var seed: UInt64? = nil
    var seedProgress: Bool = false
    var fixture: String? = nil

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
        }
        if let value = UITestConfig.value(after: "-uitest-fixture", in: args), !value.isEmpty {
            fixture = value
        }
    }

    static func fromProcess() -> UITestConfig {
        return UITestConfig(arguments: ProcessInfo.processInfo.arguments)
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
