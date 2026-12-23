import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SudokuCore

/// What is shared: the card's PNG and nothing else (no text, no link). The file name is like 「数独-简单-3.png」.
struct SharePNG: Transferable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType.png) { (item: SharePNG) -> Data in
            return item.data
        }
        .suggestedFileName { (item: SharePNG) -> String? in
            return item.fileName
        }
    }
}

/// The share card's file name, from `S` texts only: the app name and the game title, joined by hyphens.
enum ShareFile {
    static func name(_ request: GenerationRequest) -> String {
        return name(parts: [S.appTitle, S.gameTitle(request)])
    }

    /// Letters and digits of every part (anything else separates words), joined by "-", plus ".png":
    /// ["数独", "简单 · 3"] → 「数独-简单-3.png」. "sudoku.png" if nothing is left.
    static func name(parts: [String]) -> String {
        var words: [String] = []
        for part in parts {
            let pieces: [String] = part.components(separatedBy: CharacterSet.alphanumerics.inverted)
            for piece in pieces where !piece.isEmpty {
                words.append(piece)
            }
        }
        if words.isEmpty {
            return "sudoku.png"
        }
        return words.joined(separator: "-") + ".png"
    }
}

/// One rendered share card: `image` / `png` is the full card, which is shared and stored; the sheet shows `preview`,
/// the panel cut out of that same image.
struct ShareCardItem: Identifiable {
    let id: UUID = UUID()
    let image: UIImage
    let png: Data
    /// `ShareCardPreview.image` of `image` (the full image if it could not be cut).
    let preview: UIImage
    /// The game's mode and the appearance the card was rendered in: the share page's background follows both.
    let mode: GameMode
    let dark: Bool
    /// `ShareCardRenderer.spokenSummary`: the preview's accessibility label and the `SharePreview` title.
    let summary: String
    let fileName: String

    /// Renders the card of a finished game once; nil if the system could not render or encode it.
    @MainActor
    static func make(facts: ShareCardFacts, dark: Bool) -> ShareCardItem? {
        guard let image = ShareCardRenderer.image(facts: facts, dark: dark), let png = image.pngData() else {
            return nil
        }
        return ShareCardItem.item(image: image, png: png, facts: facts, dark: dark)
    }

    /// `make` ahead of the tap (polish P11, C4): the same image and the same bytes, but the PNG, the slower half, is
    /// encoded off the main thread. Only the rendering needs the main actor.
    @MainActor
    static func prepare(facts: ShareCardFacts, dark: Bool) async -> ShareCardItem? {
        guard let image = ShareCardRenderer.image(facts: facts, dark: dark) else { return nil }
        let encoded: Data? = await Task.detached(priority: TaskPriority.utility) { () -> Data? in
            return image.pngData()
        }.value
        guard let png = encoded else { return nil }
        return ShareCardItem.item(image: image, png: png, facts: facts, dark: dark)
    }

    private static func item(image: UIImage, png: Data, facts: ShareCardFacts, dark: Bool) -> ShareCardItem {
        return ShareCardItem(image: image, png: png, preview: ShareCardPreview.image(from: image) ?? image,
                             mode: facts.mode, dark: dark, summary: ShareCardRenderer.spokenSummary(facts),
                             fileName: ShareFile.name(facts.request))
    }
}

/// The share card a victory screen holds ready for a tap on 「分享」 (polish P11, C4). A card belongs to one appearance;
/// in the other one there is none until it has been made again.
struct PreparedShareCard {
    /// Pause between the end of the celebration and the rendering, so the two never share a frame.
    static let rest: Double = 0.3

    private var card: ShareCardItem? = nil

    /// Time to make the card: nothing moves on the victory screen any more, and the app is in front.
    static func isDue(settled: Bool, confetti: Bool, active: Bool) -> Bool {
        return settled && !confetti && active
    }

    /// The card ready for a tap in this appearance; nil = make it at the tap.
    func item(dark: Bool) -> ShareCardItem? {
        guard let ready = card, ready.dark == dark else { return nil }
        return ready
    }

    mutating func keep(_ item: ShareCardItem?) {
        card = item
    }

    /// The app now shows this appearance: a card of the other one goes.
    mutating func appearance(dark: Bool) {
        if item(dark: dark) == nil {
            card = nil
        }
    }
}
