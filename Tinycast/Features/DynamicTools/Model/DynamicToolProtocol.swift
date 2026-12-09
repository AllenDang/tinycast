import Foundation

enum DynamicToolValue: Codable, Equatable, Sendable {
    case text(String), flag(Bool), number(Int)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            self = .text(text)
        } else if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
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
        }
    }

    var text: String? { if case .text(let value) = self { value } else { nil } }
    var flag: Bool? { if case .flag(let value) = self { value } else { nil } }
    var number: Int? { if case .number(let value) = self { value } else { nil } }
}

struct DynamicToolEvent: Encodable, Sendable {
    enum Kind: String, Encodable { case hello, activate, select, change, loadMore, close }

    let type: Kind
    var version: Int?
    var revision: Int?
    var source: String?
    var row: String?
    var values: [String: DynamicToolValue]?
    var argument: String?

    static let close = Self(type: .close)

    static func hello(argument: String?) throws -> Self {
        guard (argument?.utf8.count ?? 0) <= DynamicToolViewState.maximumInput else {
            throw DynamicToolError.invalid("The launch argument exceeds 8 KiB.")
        }
        return Self(type: .hello, version: DynamicToolManifest.protocolVersion, argument: argument)
    }

    func encoded() throws -> Data {
        var data = try JSONEncoder().encode(self)
        guard data.count <= DynamicToolLines.maximumLine else {
            throw DynamicToolError.invalid("The tool event is too large.")
        }
        data.append(10)
        return data
    }
}

struct DynamicToolUpdate: Decodable, Sendable {
    enum Operation: String, Decodable, Sendable { case append, replace }

    let target: String
    let op: Operation
    var text: String?
    var rows: [DynamicToolRow]?
    var progress: Double?
    var disabled: Bool?
    var label: String?
    var value: DynamicToolValue?
    var options: [DynamicToolOption]?
    var emptyText: String?
    var hasMore: Bool?
    var metadata: [DynamicToolMetadata]?
    var image: Data?

    var hasReplacementFields: Bool {
        progress != nil || disabled != nil || label != nil || value != nil || options != nil
            || emptyText != nil || hasMore != nil || metadata != nil || image != nil
    }
}

struct DynamicToolMessage: Decodable, Sendable {
    enum Kind: String, Decodable, Sendable { case view, update, batch }
    private enum CodingKeys: String, CodingKey { case type, version, revision, components, updates, followBottom, footer }

    let type: Kind
    let version: Int?
    let revision: Int
    let components: [DynamicToolComponent]?
    let followBottom: Bool?
    let footer: String?
    let updates: [DynamicToolUpdate]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(Kind.self, forKey: .type)
        version = try container.decodeIfPresent(Int.self, forKey: .version)
        revision = try container.decode(Int.self, forKey: .revision)
        components = try container.decodeIfPresent([DynamicToolComponent].self, forKey: .components)
        followBottom = try container.decodeIfPresent(Bool.self, forKey: .followBottom)
        footer = try container.decodeIfPresent(String.self, forKey: .footer)
        guard type == .view || (!container.contains(.followBottom) && !container.contains(.footer)) else {
            throw DynamicToolError.invalid("Only a view can set followBottom or footer.")
        }
        updates = type == .update ? [try DynamicToolUpdate(from: decoder)]
            : try container.decodeIfPresent([DynamicToolUpdate].self, forKey: .updates)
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
