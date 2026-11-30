# 数独 · Sudoku

一款使用 SwiftUI 与 iOS 26 Liquid Glass 设计的数独应用，支持经典数独与杀手数独、确定性关卡与自定义难度。

A SwiftUI Sudoku app for iOS 26 (Liquid Glass) with classic and killer modes, deterministic seeded levels and custom difficulty.

## 构建 / Build

```sh
brew install xcodegen
xcodegen generate
open Sudoku.xcodeproj
```

Core logic tests: `swift test -c release`.

CI (GitHub Actions, `macos-26`) generates the project, runs the core tests and UI screenshot tests on several simulators.

## License

MIT — see [LICENSE](LICENSE).
