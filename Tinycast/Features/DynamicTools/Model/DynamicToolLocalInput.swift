import Foundation

enum DynamicToolLocalPath {
    static func isValid(_ path: String) -> Bool {
        path.hasPrefix("/") && path.utf8.count <= 4096 && !path.utf8.contains(0)
    }
}

enum DynamicToolFileSelection: String, Codable, Sendable {
    case image, images, folder

    static let maximumCount = 8

    var emptyValue: DynamicToolValue { self == .images ? .paths([]) : .text("") }

    func accepts(_ value: DynamicToolValue) -> Bool {
        switch (self, value) {
        case (.images, .paths(let paths)):
            guard paths.count <= Self.maximumCount, Set(paths).count == paths.count,
                paths.allSatisfy(DynamicToolLocalPath.isValid) else { return false }
        case (.image, .text(let path)), (.folder, .text(let path)):
            guard path.isEmpty || DynamicToolLocalPath.isValid(path) else { return false }
        default:
            return false
        }
        return (try? JSONEncoder().encode(value)).map { $0.count <= DynamicToolViewState.maximumInput } ?? false
    }
}

struct DynamicToolMaskSource: Codable, Equatable, Sendable {
    let id: String
    let path: String?
    let image: Data?

    var isValid: Bool {
        guard DynamicToolManifest.isIdentifier(id) else { return false }
        switch (path, image) {
        case (.some(let path), nil): return DynamicToolLocalPath.isValid(path)
        case (nil, .some(let image)): return (1...DynamicToolComponent.maximumImageBytes).contains(image.count)
        default: return false
        }
    }
}

struct DynamicToolImageSource: Codable, Equatable, Sendable {
    let id: String
    let path: String

    var isValid: Bool { DynamicToolManifest.isIdentifier(id) && DynamicToolLocalPath.isValid(path) }
}

struct DynamicToolComponentDrag: Codable, Equatable, Sendable {
    let sessionID: UUID
    let source: String
    let revision: Int
    let structureRevision: Int

    static let invalid = Self(sessionID: UUID(), source: "", revision: 0, structureRevision: 0)
}
