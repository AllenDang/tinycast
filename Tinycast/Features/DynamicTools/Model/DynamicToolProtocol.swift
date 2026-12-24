import Foundation

enum DynamicToolValue: Codable, Equatable, Sendable {
    case text(String), flag(Bool), number(Int), paths([String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            self = .text(text)
        } else if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else if let paths = try? container.decode([String].self) {
            self = .paths(paths)
        } else {
            self = .number(try container.decode(Int.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text): try container.encode(text)
        case .flag(let flag): try container.encode(flag)
        case .number(let number): try container.encode(number)
        case .paths(let paths): try container.encode(paths)
        }
    }

    var text: String? { if case .text(let value) = self { value } else { nil } }
    var flag: Bool? { if case .flag(let value) = self { value } else { nil } }
    var number: Int? { if case .number(let value) = self { value } else { nil } }
    var paths: [String]? { if case .paths(let value) = self { value } else { nil } }
}

struct DynamicToolEvent: Encodable, Sendable {
    enum Kind: String, Encodable { case hello, activate, select, change, loadMore, drop, dismissDialog, committed, rejected, close }

    let type: Kind
    var version: Int?
    var revision: Int?
    var structureRevision: Int?
    var transaction: String?
    var reason: String?
    var source: String?
    var row: String?
    var paths: [String]?
    var dragSource: String?
    var values: [String: DynamicToolValue]?
    var argument: String?
    var imageMaskSourceDirectory: String?

    static let close = Self(type: .close)

    static func hello(argument: String?, imageMaskSourceDirectory: String? = nil) throws -> Self {
        guard (argument?.utf8.count ?? 0) <= DynamicToolViewState.maximumInput else {
            throw DynamicToolError.invalid("The launch argument exceeds 8 KiB.")
        }
        return Self(type: .hello, version: DynamicToolManifest.protocolVersion, argument: argument,
            imageMaskSourceDirectory: imageMaskSourceDirectory)
    }

    func encoded() throws -> Data {
        let limit = DynamicToolLines.maximumLine
        let oversized = DynamicToolError.invalid("The tool event exceeds 64 KiB. Shorten the input and try again.")
        guard values?.values.contains(where: { ($0.text?.utf8.count ?? 0) > limit }) != true else { throw oversized }
        var data = try JSONEncoder().encode(self)
        guard data.count <= limit else { throw oversized }
        data.append(10)
        return data
    }
}

struct DynamicToolDialog: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let width: Int
    let height: Int
    let roots: [String]
    let footer: String?
    let apply: String?
    let resizable: Bool?
    let fillRoot: String?

    static let widthRange = 320...1200
    static let heightRange = 240...900

    var rootIDs: [String] { roots + [footer].compactMap { $0 } }

    var isValid: Bool {
        DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(title)
            && Self.widthRange.contains(width) && Self.heightRange.contains(height)
            && (1...16).contains(roots.count) && Set(rootIDs).count == rootIDs.count
            && (fillRoot.map(roots.contains) ?? true)
    }
}

struct DynamicToolLines {
    static let maximumLine = 64 * 1024
    private var pending = Data()

    mutating func append(_ bytes: Data) throws -> [DynamicToolMessage] {
        pending.append(bytes)
        var messages: [DynamicToolMessage] = []
        var start = pending.startIndex
        while let end = pending[start...].firstIndex(of: 10) {
            guard end - start <= Self.maximumLine else { throw Self.oversized }
            messages.append(try JSONDecoder().decode(DynamicToolMessage.self, from: pending[start..<end]))
            start = end + 1
        }
        pending.removeSubrange(pending.startIndex..<start)
        guard pending.count <= Self.maximumLine else { throw Self.oversized }
        return messages
    }

    func finish() throws {
        guard pending.isEmpty else { throw DynamicToolError.invalid("Incomplete JSON Lines message.") }
    }

    private static var oversized: DynamicToolError { .invalid("A backend message exceeded 64 KiB.") }
}
