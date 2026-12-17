import Foundation

struct DynamicToolManifest: Decodable, Equatable, Sendable {
    static let protocolVersion = 3
    static let symbol = "macwindow.badge.plus"
    static let maximumBytes = 16 * 1024
    static let packageExtension = "tinycast-tool"

    let version: Int
    let id: String
    let name: String
    let keyword: String
    let entry: String

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw DynamicToolError.invalid("The tool manifest is too large.") }
        let manifest = try JSONDecoder().decode(Self.self, from: data)
        guard manifest.version == protocolVersion else { throw DynamicToolError.invalid("Unsupported manifest version.") }
        guard isIdentifier(manifest.id), isIdentifier(manifest.keyword), isLabel(manifest.name),
            isIdentifier(manifest.entry), !manifest.entry.hasPrefix(".")
        else { throw DynamicToolError.invalid("Invalid tool manifest.") }
        return manifest
    }

    static func isIdentifier(_ value: String) -> Bool {
        (1...96).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0)
        }
    }

    static func isLabel(_ value: String) -> Bool {
        (1...160).contains(value.utf8.count) && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}

struct DynamicToolInvocation {
    let keyword: String
    let argument: String

    init?(query: String) {
        let query = query.drop(while: \.isWhitespace)
        guard let separator = query.firstIndex(where: \.isWhitespace) else { return nil }
        let keyword = String(query[..<separator])
        guard DynamicToolManifest.isIdentifier(keyword) else { return nil }
        let argument = query[separator...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !argument.isEmpty else { return nil }
        self.keyword = keyword.lowercased()
        self.argument = argument
    }
}

struct DynamicTool: Equatable, Identifiable, Sendable {
    let manifest: DynamicToolManifest
    let installation: URL
    let directory: URL
    let executable: URL

    var id: String { "dynamic-tool:" + manifest.id }
}

enum DynamicToolError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let detail): detail
        }
    }
}
