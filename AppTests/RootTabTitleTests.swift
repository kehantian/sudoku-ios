import XCTest
import SwiftUI
import UIKit
@testable import Sudoku

/// The titles of the four root tabs (`RootTabTitle`; KT: 「首页位置满意，顺手把记录、教学、更多三个 Tab 的标题高度也齐平一下」).
/// Every test goes over `AppTab.allCases`, so a tab cannot get a rule, a font or a height of its own. That each screen
/// uses them is checked on the screen: `checkRootTitles` in the UI tests compares the four titles in one launch.
final class RootTabTitleTests: XCTestCase {

    /// The bar row of an iPhone (`HomeMetrics.compactTitleBarAllowance`), and the middle of its buttons, where the
    /// system centres a title.
    private static let row: CGFloat = HomeMetrics.compactTitleBarAllowance
    private static let buttonMiddle: CGFloat = 44 / 2
    /// How far the glyphs reach below the middle of a title, per point of its size (15.7 pt at 34 pt, read off the
    /// iPhone 17 screenshots: 数独, 记录, 教学 and 更多 within 0.3 pt).
    private static let reach: CGFloat = 15.7 / 34

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    /// iPhone at the usual type sizes: in the bar row, 12 pt lower than the system would put it. iPad and accessibility
    /// type sizes: the system's large title.
    func testTheTitleStandsInTheBarRowOnlyWhereThatRowIsEmpty() {
        XCTAssertTrue(RootTabTitle.inBarRow(regularWidth: false, accessibilitySize: false))
        XCTAssertFalse(RootTabTitle.inBarRow(regularWidth: false, accessibilitySize: true))
        XCTAssertFalse(RootTabTitle.inBarRow(regularWidth: true, accessibilitySize: false))
        XCTAssertFalse(RootTabTitle.inBarRow(regularWidth: true, accessibilitySize: true))
        XCTAssertEqual(RootTabTitle.drop, 12)
    }

    /// `.xxxLarge` is the largest type size with the title in the bar row; the next one is an accessibility size.
    func testTheLargestTypeSizeInTheBarRow() {
        let inRow: [DynamicTypeSize] = DynamicTypeSize.allCases.filter { (size: DynamicTypeSize) -> Bool in
            return RootTabTitle.inBarRow(regularWidth: false, accessibilitySize: size.isAccessibilitySize)
        }
        XCTAssertEqual(inRow.max(), DynamicTypeSize.xxxLarge)
        XCTAssertEqual(inRow.count, 7)
    }

    /// The titles are the names of the tabs (「数独」 on 「游戏」), in every language, and each has its own identifier;
    /// the home keeps `home_title`.
    func testEveryTabHasItsTitleAndIdentifier() {
        for language in L10n.supported {
            L10n.use(language: language)
            XCTAssertEqual(AppTab.allCases.map { RootTabTitle.text($0) },
                           [S.appTitle, S.tabHistory, S.tabLearn, S.more], language)
            for tab in AppTab.allCases {
                XCTAssertFalse(RootTabTitle.text(tab).isEmpty, tab.rawValue + " in " + language)
            }
        }
        XCTAssertEqual(AppTab.allCases.map { RootTabTitle.identifier($0) },
                       ["home_title", "history_title", "learn_title", "more_title"])
    }

    /// The four titles are equally high in a language, so the system centres them on the same line, at the default type
    /// size and at the largest one in the bar row. (`L10nFitTests` checks that they fit the row's width.)
    @MainActor
    func testTheTitlesOfAllTabsAreEquallyHigh() {
        for language in L10n.supported {
            L10n.use(language: language)
            for text in [DynamicTypeSize.large, DynamicTypeSize.xxxLarge] {
                let heights: [CGFloat] = AppTab.allCases.map { (tab: AppTab) -> CGFloat in
                    let host = UIHostingController(rootView: RootTabTitleLabel(tab: tab)
                        .environment(\.dynamicTypeSize, text))
                    return host.sizeThatFits(in: CGSize(width: 358, height: 10_000)).height
                }
                for height in heights {
                    XCTAssertGreaterThan(height, 30, language + " at \(text)")
                    XCTAssertEqual(height, heights[0], accuracy: 0.5, language + " at \(text)")
                }
            }
        }
    }

    /// 记录, 教学 and 更多: the first section keeps clear of the lowered title, by 16 pt at the default type size (34 pt)
    /// and by the 12 pt between two tiles at the largest one in the bar row (40 pt). The glyphs end inside the bar row,
    /// where the cover is opaque, so rows never touch them while scrolling either.
    func testTheListKeepsClearOfTheTitle() {
        let titles: [(points: CGFloat, clear: CGFloat)] = [(points: 34, clear: 16), (points: 40, clear: 12)]
        for title in titles {
            let what: String = String(describing: title.points) + " pt title"
            let middle: CGFloat = RootTabTitleTests.buttonMiddle + RootTabTitle.drop
            let edge: CGFloat = middle + RootTabTitleTests.reach * title.points
            XCTAssertLessThanOrEqual(edge, RootTabTitleTests.row, what + " leaves the bar row")
            XCTAssertGreaterThanOrEqual(RootTabTitleTests.row + RootTabTitle.listTopMargin - edge, title.clear, what)
        }
    }

    /// The first card of a list starts about level with the hero of the home (whose place depends on the height of the
    /// iPhone): within 3 pt on the 17e and the 17, 8 pt on the Pro Max.
    func testTheFirstCardStartsAboutLevelWithTheHero() {
        let phones: [(name: String, size: CGSize, slack: CGFloat)] = [
            (name: "17e", size: CGSize(width: 390, height: 660), slack: 3),
            (name: "17", size: CGSize(width: 402, height: 675), slack: 3),
            (name: "Pro Max", size: CGSize(width: 440, height: 757), slack: 8)
        ]
        for phone in phones {
            for start in [true, false] {
                let m = HomeMetrics(size: phone.size, accessibilitySize: false, compactHero: start)
                XCTAssertEqual(m.topInset, RootTabTitle.listTopMargin, accuracy: phone.slack, phone.name)
            }
        }
    }
}
