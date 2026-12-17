import CoreGraphics
import Foundation

@MainActor
@Observable
final class DynamicToolMaskSession {
    let id: String
    let source: DynamicToolMaskSource
    private(set) var image: CGImage?
    private(set) var history = DynamicToolMaskHistory()
    var pendingHistory: DynamicToolMaskHistory?
    private(set) var error: String?
    var mode: DynamicToolMaskStroke.Mode = .add
    var brushSize: Double = 20

    init(id: String, source: DynamicToolMaskSource) {
        self.id = id
        self.source = source
    }

    var isLoading: Bool { image == nil && error == nil }

    func load(_ result: Result<CGImage, Error>) {
        switch result {
        case .success(let image): self.image = image
        case .failure(let error): self.error = error.localizedDescription
        }
    }

    func updateDraft(_ history: DynamicToolMaskHistory) {
        self.history = history
        error = nil
    }

    func finish(_ result: Result<String, Error>, history: DynamicToolMaskHistory) -> String? {
        pendingHistory = nil
        switch result {
        case .success(let path):
            self.history = history
            error = nil
            return path
        case .failure(let error):
            self.error = error.localizedDescription
            return nil
        }
    }
}
