import SwiftUI
import UIKit
import SudokuCore

/// Renders `ShareCardView` to the image that is shared (improvement plan C, slice S1): 360 × 450 pt at scale 3 =
/// 1080 × 1350 px (4:5), opaque, the same on iPhone and iPad. Also builds the sentence that reads the card
/// (the preview image's accessibility label and the `SharePreview` title of slice S2).
enum ShareCardRenderer {
    static let scale: CGFloat = 3
    /// Pixel size of the rendered image.
    static let pixelWidth: Int = 1080
    static let pixelHeight: Int = 1350

    /// The card as an image of `pixelWidth` × `pixelHeight` pixels, or nil if the system could not render it.
    @MainActor
    static func image(facts: ShareCardFacts, dark: Bool,
                      backdrop: ShareCardBackdrop = ShareCardBackdrop.mesh) -> UIImage? {
        let card: ShareCardView = ShareCardView(facts: facts, dark: dark, backdrop: backdrop)
        let renderer: ImageRenderer<ShareCardView> = ImageRenderer(content: card)
        renderer.scale = scale
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: ShareCardMetrics.size.width,
                                                 height: ShareCardMetrics.size.height)
        return renderer.uiImage
    }

    /// The card as PNG data (what is shared), or nil if it could not be rendered or encoded.
    @MainActor
    static func png(facts: ShareCardFacts, dark: Bool,
                    backdrop: ShareCardBackdrop = ShareCardBackdrop.mesh) -> Data? {
        guard let rendered = image(facts: facts, dark: dark, backdrop: backdrop) else { return nil }
        return rendered.pngData()
    }

    /// What the card says, in the app language, from existing `S` texts:
    /// 「经典 · 简单 · 3，用时 12:34，新纪录，3 颗星中的 2 颗，提示 1，错误 0，连胜 4，最佳连胜」 (the streak only for
    /// infinite games).
    static func spokenSummary(_ facts: ShareCardFacts) -> String {
        var parts: [String] = [
            S.historyTitle(facts.request),
            S.victoryTimeLabel(TimeFormat.clock(facts.seconds), record: facts.celebratesRecord),
            S.starsSpoken(earned: facts.earnedStars),
            S.hintsLabel(facts.hints),
            S.mistakesLabel(facts.mistakes),
        ]
        if let streak = facts.streak {
            parts.append(S.victoryStreakLabel(streak, best: facts.celebratesStreak))
        }
        return L10n.list(parts, .label)
    }
}
