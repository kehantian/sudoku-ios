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
        return ShareCardItem(image: image, png: png, preview: ShareCardPreview.image(from: image) ?? image,
                             mode: facts.mode, dark: dark, summary: ShareCardRenderer.spokenSummary(facts),
                             fileName: ShareFile.name(facts.request))
    }
}
