import Foundation

struct DynamicToolPresentation: Codable, Equatable, Sendable {
    enum BodyAlignment: String, Codable, Sendable { case center }

    var followBottom: Bool?
    var footer: String?
    var bodyAlignment: BodyAlignment?
    var dialog: DynamicToolDialog?
    var initialFocus: String?
}

enum DynamicToolMessage: Decodable, Sendable {
    case snapshot(components: [DynamicToolComponent], presentation: DynamicToolPresentation)
    case malformedTransaction(id: String, reason: String)
    case transaction(id: String, baseRevision: Int, operations: [DynamicToolOperation], presentation: DynamicToolPresentation?)

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: DynamicToolWireKey.self)
        switch try fields.decode(String.self, forKey: "type") {
        case "snapshot":
            try fields.allow(["type", "version", "components", "presentation"])
            guard try fields.decode(Int.self, forKey: "version") == DynamicToolManifest.protocolVersion else {
                throw DynamicToolError.invalid("Expected protocol v3 snapshot.")
            }
            self = .snapshot(components: try fields.decode([DynamicToolComponent].self, forKey: "components"),
                presentation: try fields.decodeIfPresent(DynamicToolPresentation.self, forKey: "presentation") ?? .init())
        case "transaction":
            let id = try fields.decode(String.self, forKey: "id")
            guard DynamicToolManifest.isIdentifier(id) else { throw DynamicToolError.invalid("Invalid transaction ID.") }
            do {
                try fields.allow(["type", "id", "baseRevision", "operations", "presentation"])
                self = .transaction(id: id, baseRevision: try fields.decode(Int.self, forKey: "baseRevision"),
                    operations: try fields.decodeIfPresent([DynamicToolOperation].self, forKey: "operations") ?? [],
                    presentation: try fields.decodeIfPresent(DynamicToolPresentation.self, forKey: "presentation"))
            } catch {
                self = .malformedTransaction(id: id, reason: String(error.localizedDescription.prefix(500)))
            }
        default: throw DynamicToolError.invalid("Expected a v3 snapshot or transaction.")
        }
    }
}

struct DynamicToolOperation: Decodable, Sendable {
    enum Kind: String, Decodable, Sendable { case put, set, remove, append }

    let kind: Kind
    let fields: [String: DynamicToolJSON]
    let id: String?
    let node: DynamicToolComponent?
    let text: String?
    let rows: [DynamicToolRow]?

    init(from decoder: Decoder) throws {
        let wire = try decoder.container(keyedBy: DynamicToolWireKey.self)
        kind = try wire.decode(Kind.self, forKey: "op")
        let allowed: Set<String> = switch kind {
        case .put: ["op", "node"]
        case .set: ["op", "id", "fields"]
        case .remove: ["op", "id"]
        case .append: ["op", "id", "text", "rows"]
        }
        try wire.allow(allowed)
        id = kind == .put ? nil : try wire.decode(String.self, forKey: "id")
        node = kind == .put ? try wire.decode(DynamicToolComponent.self, forKey: "node") : nil
        fields = kind == .set ? try wire.decode([String: DynamicToolJSON].self, forKey: "fields") : [:]
        text = try wire.decodeIfPresent(String.self, forKey: "text")
        rows = try wire.decodeIfPresent([DynamicToolRow].self, forKey: "rows")
    }

    var target: String { node?.id ?? id ?? "" }
    var writesValue: Bool { node?.value != nil || fields["value"] != nil }

    func replacingFields(of component: DynamicToolComponent) throws -> DynamicToolComponent {
        guard !fields.isEmpty, Set(fields.keys).isSubset(of: Self.mutableFields) else {
            throw DynamicToolError.invalid("Empty set or unknown component field.")
        }
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        var candidate = try decoder.decode([String: DynamicToolJSON].self, from: encoder.encode(component))
        candidate.merge(fields) { _, replacement in replacement }
        return try decoder.decode(DynamicToolComponent.self, from: encoder.encode(candidate))
    }

    private static let mutableFields: Set<String> = [
        "label", "text", "badge", "rows", "progress", "controlSize", "showLabel", "disabled", "value", "options",
        "pickerStyle", "labelPlacement", "buttonStyle", "min", "max", "children", "width", "height", "layers",
        "notifyOnChange", "emptyText", "hasMore", "gridColumns", "dropTarget", "tableHeaders", "metadata", "image",
        "imageSource", "imageHeight", "activateOnClick", "draggable", "accessoryAction", "hoverLabel", "layout",
        "selection", "filePickerStyle", "maskSource", "canvasHeight", "editorHeight", "submitOnEnter"
    ]
}

struct DynamicToolWireKey: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral value: String) { self.init(stringValue: value) }
    init?(intValue: Int) { return nil }
}

private extension KeyedDecodingContainer<DynamicToolWireKey> {
    func allow(_ names: Set<String>) throws {
        guard allKeys.allSatisfy({ names.contains($0.stringValue) }) else {
            throw DynamicToolError.invalid("Unknown protocol field.")
        }
    }
}

indirect enum DynamicToolJSON: Codable, Sendable {
    case null, flag(Bool), integer(Int), number(Double), string(String)
    case array([Self]), object([String: Self])

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let flag = try? value.decode(Bool.self) {
            self = .flag(flag)
        } else if let integer = try? value.decode(Int.self) {
            self = .integer(integer)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let array = try? value.decode([Self].self) {
            self = .array(array)
        } else {
            self = .object(try value.decode([String: Self].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .flag(let flag): try value.encode(flag)
        case .integer(let integer): try value.encode(integer)
        case .number(let number): try value.encode(number)
        case .string(let string): try value.encode(string)
        case .array(let array): try value.encode(array)
        case .object(let object): try value.encode(object)
        }
    }
}
