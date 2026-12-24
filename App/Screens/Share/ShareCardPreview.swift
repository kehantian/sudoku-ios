import SwiftUI
import UIKit

/// What the share page shows of the exported card: the opaque inner panel, cut out of the rendered image, without the
/// card's own mesh frame. The page draws the mode's mesh edge to edge, and a second mesh rectangle on it would show a
/// seam. The shared and stored PNG is always the full card.
enum ShareCardPreview {
    /// The cut lies this far inside the panel's edge, so no antialiased pixel mixed with the card's mesh is left.
    static let trim: CGFloat = 1
    static let inset: CGFloat = ShareCardMetrics.panelInset + trim
    static let radius: CGFloat = ShareCardMetrics.panelRadius - trim
    /// 334 × 424 pt of the 360 × 450 pt card (1002 × 1272 px at scale 3).
    static let size: CGSize = CGSize(width: ShareCardMetrics.size.width - 2 * inset,
                                     height: ShareCardMetrics.size.height - 2 * inset)

    /// The panel's bounding rectangle of the rendered `card`, or nil if it cannot be cut. Its four square corners still
    /// hold mesh pixels: `ShareCardPanelShape` clips them.
    static func image(from card: UIImage) -> UIImage? {
        let scale: CGFloat = card.scale
        let rect: CGRect = CGRect(x: inset * scale, y: inset * scale, width: size.width * scale,
                                  height: size.height * scale)
        guard let cut = card.cgImage?.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cut, scale: scale, orientation: card.imageOrientation)
    }
}

/// The outline of the cut panel at any preview size: its corner radius scales with the width.
struct ShareCardPanelShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = rect.width * ShareCardPreview.radius / ShareCardPreview.size.width
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
    }
}
