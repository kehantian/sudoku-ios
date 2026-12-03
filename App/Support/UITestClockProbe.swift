import SwiftUI
import SudokuCore

/// UI-test-only clock probe (teach E4b-fix, PLAN-e4b-fix §2.3): an invisible 1-pt text whose accessibility label
/// is the game clock's state and its base / elapsed time in whole milliseconds, e.g. `"paused base=318042
/// elapsed=318042"`. `test17` compares these values across the lesson sheet exactly. Built only with
/// `-uitest-clock run` (`UITestConfig.runClock`), never in normal use.
struct ClockProbe: View {
    let model: GameModel
    let identifier: String
    /// Fixed tick phase, so re-evaluating `body` does not restart the schedule.
    @State private var anchor: Date = Date()

    var body: some View {
        TimelineView(.periodic(from: anchor, by: 0.25)) { context in
            let text: String = label(at: context.date)
            Text(verbatim: text)
                .font(.system(size: 1))
                .foregroundStyle(Color.clear)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityLabel(Text(verbatim: text))
                .accessibilityIdentifier(identifier)
        }
    }

    /// `"<running|paused> base=<ms> elapsed=<ms>"`; `elapsed` = base plus the running stretch up to `date`.
    private func label(at date: Date) -> String {
        let clock: PlayClock = model.clock
        var elapsed: TimeInterval = clock.baseSeconds
        if let since = clock.runningSince {
            elapsed += max(0, date.timeIntervalSince(since))
        }
        let state: String = clock.isRunning ? "running" : "paused"
        return state + " base=" + String(ClockProbe.milliseconds(clock.baseSeconds))
            + " elapsed=" + String(ClockProbe.milliseconds(elapsed))
    }

    private static func milliseconds(_ seconds: TimeInterval) -> Int {
        return Int((seconds * 1000).rounded(.down))
    }
}
