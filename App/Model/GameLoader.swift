import Foundation
import SudokuCore

/// Off-main puzzle generation. Cancelling the calling task cancels the generation.
enum GameLoader {
    static func generate(_ request: GenerationRequest) async -> GeneratedPuzzle? {
        let task = Task.detached(priority: .userInitiated) { () -> GeneratedPuzzle? in
            return PuzzleGenerator.generate(request, isCancelled: { Task.isCancelled })
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
