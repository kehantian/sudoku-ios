# 数独 · Sudoku

一款为 iOS 26 打造的 SwiftUI 数独应用，采用原生 Liquid Glass 设计，支持 iPhone 与 iPad。

A SwiftUI Sudoku app for iOS 26 with native Liquid Glass, for iPhone and iPad.

## 功能

- **两种模式**：经典数独与杀手数独。杀手数独的笼子以虚线画在格内，笼内和标在左上角。
- **难度**：简单、中等、困难、专家四档预设，另有自定义难度：
  - 经典：提示数 22–50，以及允许使用的最高技巧；
  - 杀手：最大笼的大小，以及已知数的个数。
- **难度评级**：由逻辑求解器按所需技巧评定。经典模式的技巧依次为唯余、排除、区块、数对、数组、X 翼；杀手模式另有笼子组合与 45 法则。
- **关卡**：每种模式、每档预设各有 300 个确定性关卡。同一关卡在任何设备上都是同一道题，且关卡之间互不重复。关卡列表顶部显示进度、最快用时与总用时。
- **无限**：每种模式、每档难度（含自定义）都有一条源源不断的题目流，题目不重复，也不与关卡重复。记录完成数、连胜与最佳连胜；使用提示或跳过会中断连胜。无限题目与关卡各自保存进度，互不覆盖。
- **四个标签页**：「游戏」「记录」「教学」「更多」。进入关卡列表、无限题目选择、游戏画面和课程时，标签栏自动隐藏。
- **「游戏」（首页）**：继续最近的游戏（或开始下一关），用 Liquid Glass 开关切换经典 / 杀手模式，进入各难度、无限与自定义。
- **「记录」**：顶部一栏显示总完成数、当前连胜与最佳连胜；下方按天分组列出已结束的游戏（今天、昨天、日期），每行显示结果图标、模式 · 难度/关卡、提示数与错误数、用时，以及新纪录星标。记录完成、跳过与放弃（玩过 60 秒以上）的游戏，后两种显示为浅色。最多保留最近 1000 局；更新后记录从空开始，不补录旧游戏。
- **「教学」**：分「基础」「技巧」两组共五课——数独是什么、最后一个数（唯余、排除）、区块、数对与数组、X翼，每课 4–5 张卡片，用 ◀ ▶ 翻看。棋盘图示取自真实解题步骤，会按步骤动起来（开启「减弱动态效果」时直接显示最后一帧，点一下图示逐帧看），下方是讲解的那句话；技巧课的真题用棋盘下的 ‹ › 一步一步看，最后一张是练习：在真题棋盘上点出要找的格子。「数独是什么」最后一张是一个 4×4 小棋盘，可以自己填。「杀手数独」一组五课：为什么总是 45（一行、一列、一宫都是 45，笼子外只剩一格时它就是 45 减去笼子的和）、笼子：凑数（选 2–4 格和总和，看能凑出哪几组）、两格的 45、每组都有的数、两个笼子抢数（后三课讲讲解里的「45 法则（两格）」「笼子必有数」「笼间组合」），各以真题和练习收尾。另有「数学」一组十课：拉丁方与 36 军官（含一个不分宫的 4×4 小方阵）、一共有多少种数独、至少 17 个数、给点涂颜色、杀手数独里的数、1 加到 9、正好一次、开关和等式、换个样子（一个 4×4 小棋盘，点「换行」「换列」「镜像」看它变样）、更大的数独，配有画出来的图示。
- **讲解里的「教学 ›」**：讲解到唯余、排除、区块、数对、数组或 X翼 时，标题旁的「教学 ›」会打开对应的课程；课程打开时计时暂停，关闭后继续。
- **「更多」**：五项设置——错误提示（关闭后不标红，错误只在完成时统计）、自动提示、计时、触感反馈、外观（自动 / 浅色 / 深色），以及版本号。
- **自动提示**：游戏画面两分钟没有任何操作时，棋盘和按键之间出现一个小提示「试试第 2 行第 2 列」，对应的格子闪三下后保持高亮（有填错的数时提示「还有错误」，错误提示关闭时不闪格子）。任何操作都会让它消失；点它等于按「提示」。只出现提示不算使用提示。可在「更多」里关闭。
- **主屏幕快捷操作**：长按 App 图标：「继续游戏」（有存档时）、「经典数独」「杀手数独」（继续该模式未完成的游戏，没有就开始新的一局；若新关卡会覆盖另一模式未完成的关卡，则打开该模式的关卡列表，绝不覆盖存档）、「教学」。安装后需先打开一次 App 才会出现。
- **确认**：游戏菜单里的「重新开始」和「跳过」（无限模式）都会先弹出确认。
- **辅助**：笔记、撤销、擦除、提示；选中格所在行、列、宫以及相同数字的高亮。
- **其他**：数字键盘显示每个数字的剩余个数；计时器在应用进入后台时暂停；游戏自动保存；完成后显示用时、提示数、错误数（无限模式显示连胜）。
- **体验**：Liquid Glass 界面，浅色与深色模式，动态字体，无障碍标签（三种语言）。
- **语言**：简体中文（源语言）、繁體中文（台湾用语：「列」为横、「行」为直）和 English，跟随 iPhone 的语言（也可在 设置 › App › 数独 › 语言 单独设置）；其他语言显示英文。**繁體中文与 English 已经 KT 审阅定稿**（目录中状态为 `translated`）。

## Features

- **Modes:** classic and killer. Killer cages are drawn as dashed outlines inside the cells, with the cage sum in the top-left corner.
- **Difficulty:** four presets (easy, medium, hard, expert) plus a custom difficulty:
  - classic: number of clues (22–50) and the highest technique allowed;
  - killer: maximum cage size and number of given digits.
- **Grading:** a logic solver rates each puzzle by the techniques it needs: naked and hidden singles, locked candidates, pairs, triples and X-Wing, plus cage combinations and the rule of 45 for killer.
- **Levels:** 300 deterministic levels per mode and preset. Level N is the same puzzle on every device, and no two levels repeat. The level list shows progress, the fastest time and the total of the best times.
- **Infinite (无限):** an endless stream of puzzles per mode and difficulty, including custom. Streams never repeat a puzzle and never repeat a level. Each stream tracks puzzles solved, the current streak and the best streak; a hint or a skip ends the streak. Infinite games and level games are saved separately, so starting one never discards the other.
- **Four tabs:** 「游戏」 (play), 「记录」 (history), 「教学」 (learn) and 「更多」 (more). The tab bar is hidden on pushed screens: the level list, the infinite picker, the game and a lesson. Each stack shows or hides the bar from its own path (empty = root = bar), so the bar comes back together with the pop instead of after it.
- **「游戏」 (home):** continue the most recent game (or start the next level), switch between classic and killer with a Liquid Glass switch (glass track, tinted glass thumb that morphs between the two segments), open the presets, the infinite picker and custom.
- **「记录」 (history):**
  - a strip on top with the total solved, the current streak and the best streak;
  - below it, the ended games grouped by day (today, yesterday, then the date), each with an outcome icon, mode · difficulty or level, hints and mistakes, the time, and a star for a new best;
  - completed, skipped and abandoned games (played for at least 60 s); the last two are dimmed;
  - the newest 1000 games are kept. The list starts empty after the update; older games are not back-filled.
- **「教学」 (learn):** five lessons in two groups, 基础 (basics) and 技巧 (techniques): what sudoku is, the last digit (naked and hidden singles), locked candidates, pairs and triples, and X-Wing.
  - Each lesson has 4–5 cards, stepped with ◀ ▶. The board figures come from real solving steps, with the explain sentence under them. They play as short drawn animations (sweeps, rings, links, struck candidates); with Reduce Motion they show the final frame, and a tap steps through the key frames.
  - A 杀手数独 (killer) group (0.4.0) adds two technique lessons: why always 45 (a row, column or box sums to 45, so the one cell outside the cages lying wholly in it is 45 minus their sums) and making sums in cages (a combination explorer: choose 2–4 cells and a sum, see every digit combination as chips). Each ends with a real killer puzzle and a practice card whose board draws the cages. E6 adds three explain-only killer techniques — 45 法则（两格） (two cells left by the 45 rule, as a sum or a difference), 笼子必有数 (a digit in every combination of a cage, locked into one row, column or box) and 笼间组合 (two cages in one unit competing for a digit) — which explanations use before falling back to trial, never in grading; each has its lesson (两格的 45, 每组都有的数, 两个笼子抢数) with a demo on shipped killer 专家 84 and a practice card.
  - A 数学 (math) group adds six lessons with drawn figures (no explain chip links to them): Latin squares and the 36 officers (with a 4 × 4 board without boxes to fill), how many sudokus there are, at least 17 clues, sudoku as dot colouring, the numbers of killer cages, adding 1 to 9, exact cover (exactly once), switches and equations, symmetries (a 4 × 4 board with keys that swap rows, swap columns or mirror it, still a sudoku), and bigger sudokus.
  - A technique lesson then has a real puzzle, stepped with the ‹ › under the board, and ends with a practice card: tap the cells the card asks for on that puzzle's board (wrong taps are named on the status line, 「重来」 starts over).
  - 数独是什么 ends with a 4 × 4 board to fill in (tap a cell, then 1–4; repeats are shown red).
- **「教学 ›」 in explain mode:** on a naked or hidden single, locked candidates, a pair, a triple, an X-Wing, a cage combination or enumeration, or the rule of 45, the chip next to the title opens that lesson as a sheet. The game clock pauses while the sheet is open and runs again when it closes.
- **「更多」 (more):** the version line and five settings:
  - error hints: when off, nothing turns red and mistakes are only counted for the completion screen;
  - auto hints (「自动提示」, on by default);
  - timer, haptics, and appearance (auto, light or dark).
- **Idle hint (APP-18):** after two minutes without any input on the game screen, a small glass capsule between the board
  and the keys names where to look (「试试第 2 行第 2 列」, "Try row 2, column 2") and that cell flashes three times, then
  keeps a soft accent ring. With wrong digits on the board it says 「还有错误」 and flashes the wrong cells only while error
  hints are on. Any input hides it; tapping it is the same as 「提示」 (it opens the explanation on its first card). Showing
  it counts as nothing: no hint, no assisted mark, the infinite streak is kept.
- **Home Screen quick actions:** long-press the app icon for 「继续游戏」 (Continue Game, only while a save exists), 「经典数独」 / 「杀手数独」 (Classic / Killer Sudoku: resume that mode's unfinished game, else start a new one; if a new level would replace the other mode's unfinished level in the shared level slot, that mode's level list opens instead, so no save is ever overwritten) and 「教学」 (Learn). The items are set by the app (dynamic, in its language), so they appear after the first launch following an install.
- **Confirmations:** 「重新开始」 (restart) and 「跳过」 (skip, infinite games) in the game's ⋯ menu ask first (「重新开始这一局？」 / 「跳过这一题？」).
- **Help while playing:** notes, undo, erase and hints; highlights for the selected cell's row, column and box and for equal digits.
- **Also:**
  - the number pad shows how many of each digit remain;
  - the timer pauses in the background;
  - games auto-save;
  - the completion screen shows the time, hints and mistakes, and the streak in infinite mode.
- **Accessibility and appearance:** Liquid Glass UI, light and dark mode, Dynamic Type, and accessibility labels in every language.
- **Languages:** Simplified Chinese (the source), Traditional Chinese (Taiwan usage: 列 = row, 行 = column) and English, following the iPhone's language (or the app's own language in Settings › Apps › Sudoku); any other language shows English. **The Traditional Chinese and English texts are final, accepted after KT review** (state `translated` in `App/Localization/Localizable.xcstrings`).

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
| `AppTests` | Hosted app unit tests (`SudokuAppTests`): String Catalog tables, language resolution, zh-Hans / zh-Hant / English goldens and plurals, German and French grammar samples |
| `App` | SwiftUI app; all Liquid Glass calls live in `App/Support/GlassStyles.swift` |
| `App/AppIcon.icon` | The app icon: a layered Icon Composer document (`icon.json` + layer SVGs), compiled by Xcode 26 |
| `design/icon` | Icon source of truth: layer SVGs and the colour table; see [design/icon/README.md](design/icon/README.md) |
| `UITests` | XCUITest screenshot flows (light and dark) |
| `scripts` | CI helpers, including the app-icon checks (`verify-icon.sh`) and renders (`render-icon.sh`) |

Generation is deterministic. Budgets are counted in solver work units, never in wall-clock time, so a slow device and a fast one produce the same level.

## CI

CI runs automatically only on pushes to `main`; on any other branch, start it manually (Actions → CI → Run workflow,
or `gh workflow run ci.yml --ref <branch>`). GitHub Actions runs these jobs:

1. **Core** (`macos-26`): `swift build` and `swift test -c release` for the core package (artifact `logs-core`).
2. **App**, nine jobs in parallel (`macos-26`): two shards for each simulator (iPhone 17, iPhone 17e, iPhone 17 Pro
   Max and iPad Pro 13-inch (M5)) and a third one for the iPhone 17e. Each one generates the project, builds for
   testing, and runs its shard of the UI screenshot tests on its device in light and dark mode
   (`scripts/run-ui-tests.sh`, 5th argument; step limit 30 min, deadline 27 min). Shard 1 is `HomeScreenIconTests`,
   `test01`–`test15`, `test25_MinefieldHome` and `test32_LargeText`; shard 3 is `LanguageScreenshotTests`; shard 2 is
   every other UI test (the whole `SudokuUITests` target minus shards 1 and 3, so a new test always runs). One shard
   took at most about 19 min (iPad) in the estimate from CI run 47307200644, against about 34 min for a whole device.
   Only the iPhone 17 shard 1 job also checks that the layered app icon is in the built app
   (`scripts/verify-icon.sh`), renders it with Apple's `ictool` (artifact `icon-renders`), checks the localizations
   (`scripts/verify-localizations.sh`), and runs the unit tests (`SudokuCoreTests` and the hosted `SudokuAppTests`).
   Every UI launch pins the app's language (zh-Hans by default, `-AppleLanguages`), so the simulator's own language
   does not matter; the extra language launches run on one device each (matrix `langs`): English on the iPhone 17e
   (`test30_LanguageEnglish`, its second launch under Dutch, a language the app does not ship, which must show
   English), Traditional Chinese on the iPhone 17 (`test31_LanguageTraditional`), both in shard 2; German and
   French on the iPhone 17e in shard 3 (`test34_LanguageGerman`, `test35_LanguageFrench`, locally
   `LANGS="de,fr" ./scripts/run-ui-tests.sh "iPhone 17e" "iPhone 16e" iPhone-17e 27 3`). The launch at an
   accessibility text size (`test32_LargeText`, matrix `large_text`, locally
   `LARGE_TEXT=true ./scripts/run-ui-tests.sh …`) runs on the iPhone 17e only. One failing device or shard does not
   stop the others.
3. **Collect** (`ubuntu-latest`): runs after the nine app jobs, even if one failed, and merges their screenshots
   (the shards of a device into one folder).
4. **Result** (`ubuntu-latest`): the run is green only if Core, all nine app jobs and Collect succeeded.

Commit messages: if the message of the pushed head commit contains `[core-only]` (case-insensitive), only Core
runs; the app jobs and Collect are skipped and Result checks Core alone. Manual runs always
run everything. The last push of a change should run everything. The check is a plain substring match, so a
commit that merely mentions the token in square brackets (for example while describing it) is treated as Core-only
too.

Concurrency: each job has its own group per branch (Core; each app device and shard; Collect; Result), with
cancel-in-progress. A new push therefore cancels the previous run's Core job. Only a full push cancels the
previous run's app jobs, one device and shard at a time. A `[core-only]` push leaves them running, so their screenshots and
logs still arrive.

Screenshots are uploaded as a single `screenshots` artifact with one folder per device (the app jobs upload
`shots-<device>-s<shard>` intermediates for it). The collect job checks every folder against
`scripts/expected-screenshots.txt` (`scripts/check-screenshots.py`: per device class, missing and unexpected files are
listed and fail the job when the app matrix succeeded; XCTest's automatic debug images such as `Synthesized_Event_*` and `UI_Snapshot_*` from a failed first try are listed as ignored, never as unexpected); a new or removed `snap` needs its manifest line. For a retried
test the exporter names the attachment of the last (passing) attempt and moves earlier attempts to `retries/`; a name
attached twice in one attempt gets no canonical file (`-dup<k>` copies), so the check fails. Each file is named
`<light|dark>-<name>.png` (manifest classes: `all`, `iphone`, `ipad`, or one device slug such as `iPhone-17e`):

| Name | Screen |
|---|---|
| `01-home`, `02-home-killer` | Home (classic, killer; the mode switch is the Liquid Glass `GlassModeSwitch` since APP-11); iPad also `01-home-landscape` |
| `03-levels` | Level list |
| `04-custom-classic`, `05-custom-killer` | Custom difficulty sheet |
| `06-classic-board`, `07-classic-notes`, `08-killer-board` | Game screen; iPad also `06-…-landscape`, `08-…-landscape` |
| `09-completion` | Victory screen (APP-8), still final frame: level 3 first clear = a time record (gold time + trophy), stars ★☆★ (one hint), full-screen over the dimmed board |
| `10-generated-classic-expert`, `11-generated-killer-expert` | Freshly generated expert puzzles |
| `12-home-continue` | Home with a game to continue; iPad also `12-home-continue-landscape` |
| `13-more` | 「更多」 tab (settings, including 「自动提示」 since APP-18, and version) |
| `14-infinite`, `15-infinite-board` | Infinite picker, a generated infinite puzzle |
| `16-errors-off` | Game screen with error hints off |
| `17-infinite-completion` | Victory screen of an infinite puzzle: streak chip, 下一题, no record (754 s does not beat the seeded 141 s) |
| `18-history-empty` | 「记录」 tab with no games yet (stats strip and empty state) |
| `19-history` | 「记录」 tab with games; iPad also `19-history-landscape` (light only) |
| `19-history-end` | iPhone only (light): the 「记录」 list scrolled to its end, above the tab bar |
| `20-home-screen`, `21-home-icon` | Home screen of the simulator with the app icon, and a crop around the icon (light only). SpringBoard names the icon in the simulator's language: 「Sudoku」 on CI's English simulators since APP-7 (数独 / 數獨 in Chinese) |
| `22-explain` | Explain mode (提示): light = the first digit of the `classic-progress` fixture after its mistake card (r2c2 = 7, one card, no counter), dark = a hidden single from the givens; iPad also `22-explain-landscape` (light only) |
| `23-explain-killer` | Explain mode on the `killer-progress` fixture (a real 提示 tap, APP-19): step 1 of 2 for r4c7, the 24-cage with one cell left (「24 − 19 = 5」), counter 「1/2」 |
| `24-learn` | 「教学」 tab: the lesson list |
| `24-learn-scrolled` | iPhone only: the lesson list scrolled up; its rows fade out below the title |
| `25-lesson` | A lesson card (最后一个数, card 1: the figure, the explain sentence, the card text; light and dark); iPad also `25-lesson-landscape` (light only) |
| `26-lesson-demo` | The demo card of 最后一个数: a real puzzle stepped with ‹ › (light and dark) |
| `27-lesson-sheet` | Explain mode → 「教学 ›」: the lesson as a sheet over the game, clock paused (light and dark) |
| `27-lesson-sheet-closed` | The game screen right after ✕ closes that sheet, with its clock (light and dark; test only). Light: a frozen clock. Dark: the clock runs again, so it may read 1-2 s past the paused value (the screenshot is taken just after closing) |
| `28-home-after-pop` | Home right after Back from the level list, tab bar back (light only; test only, `test18_TabBarPop`). Taken with animations on (`-uitest-animations on`), so it is not a pixel reference |
| `29-lesson-exercise` | 数独是什么 card 5: the 4 × 4 board with a repeated 2 in row 1 and its status line (light only; `test19_LessonFigures`, taken with `-uitest-motion 1`) |
| `30-lesson-figure` | X翼 card 2: the frozen final frame of the drawn figure (rectangle, diagonals, struck candidates) (dark only) |
| `31-completion-killer-record` | Victory screen of `killer-almost` (killer 简单 level 2, 402 s beats the seeded 689 s): three stars, gold time + trophy (`test20_VictoryRecordAndMotion`; light is taken after the real sequence with `-uitest-motion 1` has settled, dark is the still frame) |
| `32-lesson-math` | 拉丁方与 36 军官 card 2 (数学 group): the 4 × 4 board without boxes, rows and columns only, back at its start text after a row conflict was made and cleared (light only; `test21_MathLessons`, taken with `-uitest-motion 1`) |
| `33-lesson-cages` | 笼子：凑数 card 3 (杀手数独 group): the combination explorer at 2 cells / 10 with its 4 chips 19, 28, 37, 46, after the explorer on card 1 was used (dark only; `test22_KillerLessons`) |
| `34-lesson-killer` | 两格的 45 card 5 (杀手数独 group): the practice board on the first 45 法则（两格） step of killer 专家 84 with both cells found, 「找到了。」 (dark only; `test22_KillerLessons`) |
| `35-idle-hint` | The idle hint (APP-18) on `classic-idle` after 3 s of quiet (`-uitest-idle-hint 3`): the capsule 「试试第 2 行第 2 列」 and the static accent ring on r2c2; iPhone: in the board → keys gap; iPad: inside the board; iPad also `35-idle-hint-landscape` (light only, the capsule above the keys) (`test23_IdleHint`) |
| `36-explain-goal` | The answer card that 提示 opens on (APP-19): 「下一个数」, 「第 4 行第 7 列填 5。下面 2 步说明为什么。」, r4c7 filled with the accent 5, no counter (`killer-progress`, light and dark; `test16_Explain`) |
| `40-restart-confirm` | The open 「重新开始这一局？」 dialog over the `classic-progress` fixture (light only; `test13_ErrorsOff`, after `16-errors-off`; iPad: the popover at ⋯) |
| `ax-01-home`, `ax-03-levels`, `ax-14-infinite`, `ax-19-history`, `ax-24-learn`, `ax-25-lesson` | The screens at an accessibility text size (polish P10; iPhone 17e only, light): the 「继续」 card, rows and the level header stack, the lesson scrolls above ◀ ▶ (`test32_LargeText`, `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXL`) |
| `en-23-explain-killer`, `en-08-killer-board`, `en-01-home`, `en-24-learn`, `en-25-lesson`, `en-13-more` | English (APP-7; iPhone 17e only, light): explain on the killer fixture (a real 提示 tap; step 1 of 2, the 24-cage, cell names spelled out), the board, home, the lesson list, 最后一个数 card 1, 「更多」 (`test30_LanguageEnglish`, `-AppleLanguages (en)`) |
| `en-09-completion`, `en-19-history`, `en-04-custom-classic` | English under `-AppleLanguages (nl-NL)` (an unsupported language falls back to English; the hidden probe `uitest_lang_probe` must first report `received=nl-NL shown=en`): victory screen of `classic-almost`, 「记录」 with seeded games, the custom sheet (iPhone 17e only, light) |
| `zh-Hant-22-explain`, `zh-Hant-01-home`, `zh-Hant-25-lesson` | 繁體中文 (APP-7; iPhone 17 only, light): the `classic-progress` explain card for the first digit, r2c2 (after the mistake card named 「第 5 列第 2 行」), home, 最後一個數 card 1 (`test31_LanguageTraditional`) |
| `de-01-home`, `de-04-custom-classic`, `de-09-completion`, `de-13-more`, `de-23-explain-killer`, `de-24-learn`, `de-25-lesson`, `de-41-share-card`, `de-46-mine-board`, `de-48-mine-explain` | German (i18n S4; iPhone 17e only, light): the screens of the same numbers (`test34_LanguageGerman`, `-AppleLanguages (de)`) |
| `fr-01-home`, `fr-04-custom-classic`, `fr-09-completion`, `fr-13-more`, `fr-23-explain-killer`, `fr-24-learn`, `fr-25-lesson`, `fr-41-share-card`, `fr-46-mine-board`, `fr-48-mine-explain` | French (i18n S5; iPhone 17e only, light): the screens of the same numbers (`test35_LanguageFrench`, `-AppleLanguages (fr)`) |

Logs are per device and shard in `logs-app-<device>-s<shard>` (the unit-test log is in `logs-app-iPhone-17-s1`). The
result bundle of any failing device and shard is uploaded too (`xcresult-<device>-s<shard>`, and `xcresult-unit` for
the unit tests).

UI tests run with animations off, and lesson figures show their final frame. The idle hint is off in UI tests unless a launch passes `-uitest-idle-hint <seconds>` (`test23_IdleHint` uses 3), so no other screenshot can show it; its flash is the static frame there. `test19_LessonFigures` passes `-uitest-motion 1` in its first launch so one figure really plays (time path) and replays on a tap. Only `test18_TabBarPop`, `test33_HomeCardZoom` and the pushed launch of `test24_HomeLayoutProbe` pass
`-uitest-animations on` (animations stay on, and with them the zoom transitions; every other launch shows a screen at
once). `test18_TabBarPop` also passes `-uitest-nav-probe on`: hidden probes on the 「游戏」 and 「教学」 stack roots record, in the app, when the path became
empty and when the root's height settled at its tab-bar value. The test asserts that this takes at most 0.4 s and that
the root never grows to a no-bar height and shrinks back, covers a pop from the game to the level list and a cancelled
edge swipe (the bar stays hidden), and runs in one launch. Probe labels are parsed strictly (`NavProbeRecord`; a missing
or malformed field fails the test, `NavProbeParserTests` checks the parser without a launch); the pop must be in the
probe's own record (after the Back tap, ending at the bar height), and the cancelled swipe must show that the
interactive pop started (the root appeared and left again, or moved) without a committed pop. `test33_HomeCardZoom`
checks the same for a game that zooms out of the 「继续」 card, that a drag down does not close the game, and that the
card is drawn again after each way back.

## License

MIT — see [LICENSE](LICENSE).
