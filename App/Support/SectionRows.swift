import SwiftUI

/// Layout of the rows of 记录, 教学 and 更多 (polish P3, A6). A section of these lists is one list row that holds all its
/// rows, so that one glass surface can lie behind the whole section (`glassSection`); the numbers below give the rows
/// the size and insets the system gave them as separate list rows (measured on the CI screenshots, iOS 26).
enum SectionRowMetrics {
    /// Above and below a one-line body text: a 52 pt row.
    static let textInset: CGFloat = 16
    /// Above and below other content (a 44 pt 教学 row: 74 pt; the segmented picker of 更多: 61 pt).
    static let controlInset: CGFloat = 15

    /// Leading and trailing inset of the rows on a screen `width` points wide.
    static func sideInset(width: CGFloat) -> CGFloat {
        return width >= 414 ? 20 : 16
    }
}

extension View {
    /// Makes a stack of rows one glass section of an inset-grouped list: the rows' side insets, the surface, and a
    /// list row without insets, background or separator of its own.
    func glassSectionListRow(width: CGFloat) -> some View {
        return self
            .frame(maxWidth: .infinity)
            .padding(.horizontal, SectionRowMetrics.sideInset(width: width))
            .glassSection()
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// Hairline on the lower edge of a row, from `leading` (where the row's title starts) to its trailing edge; the
    /// last row of a section has none. It takes no height, like the system separator.
    func sectionRowSeparator(leading: CGFloat, last: Bool = false) -> some View {
        return self.overlay(alignment: .bottom) {
            if !last {
                Divider()
                    .padding(.leading, leading)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
