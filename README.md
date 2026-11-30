# 数独 · Sudoku

一款为 iOS 26 打造的 SwiftUI 数独应用，采用原生 Liquid Glass 设计，支持 iPhone 与 iPad。

A SwiftUI Sudoku app for iOS 26 with native Liquid Glass, for iPhone and iPad.

## 功能

- **两种模式**：经典数独与杀手数独。杀手数独的笼子以虚线画在格内，笼内和标在左上角。
- **难度**：简单、中等、困难、专家四档预设，另有自定义难度：
  - 经典：提示数 22–50，以及允许使用的最高技巧；
  - 杀手：最大笼的大小，以及已知数的个数。
- **难度评级**：由逻辑求解器按所需技巧评定。经典模式的技巧依次为唯余、排除、区块、数对、数组、X 翼；杀手模式另有笼子组合与 45 法则。
- **关卡**：每种模式、每档预设各有 300 个确定性关卡。同一关卡在任何设备上都是同一道题，且关卡之间互不重复。另有随机新游戏。
- **辅助**：笔记、撤销、擦除、提示；错误高亮（可在菜单中关闭）；选中格所在行、列、宫以及相同数字的高亮。
- **其他**：数字键盘显示每个数字的剩余个数；计时器在应用进入后台时暂停；游戏自动保存，可随时「继续」；完成后显示成绩。
- **体验**：浅色与深色模式、动态字体、中文无障碍标签。

## Features

- **Modes:** classic and killer. Killer cages are drawn as dashed outlines inside the cells, with the cage sum in the top-left corner.
- **Difficulty:** four presets (easy, medium, hard, expert) plus a custom difficulty:
  - classic: number of clues (22–50) and the highest technique allowed;
  - killer: maximum cage size and number of given digits.
- **Grading:** a logic solver rates each puzzle by the techniques it needs: naked and hidden singles, locked candidates, pairs, triples and X-Wing, plus cage combinations and the rule of 45 for killer.
- **Levels:** 300 deterministic levels per mode and preset. Level N is the same puzzle on every device, and no two levels repeat. Random games are also available.
- **Help while playing:** notes, undo, erase and hints; error highlighting (can be turned off in the menu); highlights for the selected cell's row, column and box and for equal digits.
- **Also:** the number pad shows how many of each digit remain; the timer pauses in the background; games auto-save and can be resumed; a completion screen shows the result.
- **Accessibility and appearance:** light and dark mode, Dynamic Type, and Chinese accessibility labels.

## 构建 / Build

Requirements: Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open Sudoku.xcodeproj
```

Core logic tests (generator, solvers, graders, levels, save format):

```sh
swift test -c release
```

## 项目结构 / Layout

| Path | Contents |
|---|---|
| `Sources/SudokuCore` | Pure Swift: seeded PRNG, solvers, graders, classic and killer generators, level catalog, game state, save codec |
| `Tests/SudokuCoreTests` | XCTest unit tests (run by SwiftPM and by the Xcode scheme) |
| `App` | SwiftUI app; all Liquid Glass calls live in `App/Support/GlassStyles.swift` |
| `UITests` | XCUITest screenshot flows (light and dark) |
| `scripts` | CI helpers and the app-icon generator (`make_icon.py`) |

Generation is deterministic. Budgets are counted in solver work units, never in wall-clock time, so a slow device and a fast one produce the same level.

## CI

GitHub Actions (`macos-26`) runs two jobs:

1. **Core:** `swift test -c release` for the core package.
2. **App:** generates the project, builds once for testing, and runs the unit tests. It then runs the UI screenshot tests one after another on iPhone 17, iPhone 17e, iPhone 17 Pro Max and iPad Pro 13-inch (M5), in light and dark mode.

Screenshots are uploaded as a single `screenshots` artifact with one folder per device. The result bundle of any failing device is uploaded too.

## License

MIT — see [LICENSE](LICENSE).
