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
        return renderer(facts: facts, dark: dark, backdrop: backdrop).uiImage
            ?? drawnImage(facts: facts, dark: dark, backdrop: backdrop)
    }

    /// The second way to the same picture, drawn into a bitmap of our own: `ImageRenderer.uiImage` may be nil, and a tap
    /// on 「分享」 must not end in nothing.
    @MainActor
    static func drawnImage(facts: ShareCardFacts, dark: Bool,
                           backdrop: ShareCardBackdrop = ShareCardBackdrop.mesh) -> UIImage? {
        var picture: CGImage? = nil
        renderer(facts: facts, dark: dark, backdrop: backdrop).render(rasterizationScale: scale) {
            (_: CGSize, draw: (CGContext) -> Void) in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            // Font smoothing is not meant for bitmaps.
            context.setShouldSmoothFonts(false)
            // `draw` has its origin at the bottom left, as the context has.
            context.scaleBy(x: scale, y: scale)
            draw(context)
            picture = context.makeImage()
        }
        guard let image = picture else { return nil }
        return UIImage(cgImage: image, scale: scale, orientation: UIImage.Orientation.up)
    }

    @MainActor
    private static func renderer(facts: ShareCardFacts, dark: Bool,
                                 backdrop: ShareCardBackdrop) -> ImageRenderer<ShareCardView> {
        let card: ShareCardView = ShareCardView(facts: facts, dark: dark, backdrop: backdrop)
        let renderer: ImageRenderer<ShareCardView> = ImageRenderer(content: card)
        renderer.scale = scale
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(width: ShareCardMetrics.size.width,
                                                 height: ShareCardMetrics.size.height)
        return renderer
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
