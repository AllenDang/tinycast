import Foundation

struct DynamicToolViewState {
    static let maximumInput = 8 * 1024

    private(set) var revision: Int?
    private(set) var components: [DynamicToolComponent] = []
    private(set) var inputs: [String: DynamicToolValue] = [:]
    private(set) var roots: [String] = []
    private(set) var followsBottom = false
    private(set) var footer: String?
    private var indices: [String: Int] = [:]

    func component(id: String) -> DynamicToolComponent? { indices[id].map { components[$0] } }

    mutating func edit(_ value: DynamicToolValue, id: String) -> Bool {
        guard let component = component(id: id), component.disabled != true, component.accepts(value),
            inputs[id] != value else { return false }
        inputs[id] = value
        return true
    }

    func changeEvent(component id: String) -> DynamicToolEvent? {
        guard let component = component(id: id), component.type == .search || component.notifyOnChange == true else { return nil }
        return event(.change, source: id)
    }

    func activationEvent(component id: String, row: String? = nil) -> DynamicToolEvent? {
        guard let component = component(id: id) else { return nil }
        if component.type == .button, row == nil { return event(.activate, source: id) }
        if component.isCollection, let row, component.rows?.contains(where: { $0.id == row }) == true {
            return event(.select, source: id, row: row)
        }
        return nil
    }

    func loadMoreEvent(component id: String) -> DynamicToolEvent? {
        guard let component = component(id: id), component.isCollection, component.hasMore == true else { return nil }
        return event(.loadMore, source: id)
    }

    private func event(_ kind: DynamicToolEvent.Kind, source: String, row: String? = nil) -> DynamicToolEvent? {
        guard let revision, component(id: source)?.disabled != true else { return nil }
        let values = kind == .activate ? inputs : inputs.filter { component(id: $0.key)?.type != .password }
        return DynamicToolEvent(type: kind, revision: revision, source: source, row: row, values: values)
    }

    mutating func apply(_ message: DynamicToolMessage) throws {
        switch message.type {
        case .view:
            guard message.version == DynamicToolManifest.protocolVersion, let new = message.components else {
                throw DynamicToolError.invalid("The view must use protocol v\(DynamicToolManifest.protocolVersion).")
            }
            guard message.revision > (revision ?? 0) else { throw Self.invalidRevision }
            try replaceView(new, footer: message.footer)
            followsBottom = message.followBottom ?? false
            revision = message.revision
        case .update, .batch:
            guard let revision else { throw DynamicToolError.invalid("Send a view before updating it.") }
            let target = message.revision
            guard target > 0, target <= revision else { throw Self.invalidRevision }
            if target < revision { return }
            guard let updates = message.updates, (1...32).contains(updates.count) else {
                throw DynamicToolError.invalid("Expected 1–32 updates.")
            }
            var candidate = self
            for update in updates { try candidate.apply(update) }
            self = candidate
        }
    }

    private mutating func replaceView(_ new: [DynamicToolComponent], footer: String?) throws {
        guard (1...48).contains(new.count), Set(new.map(\.id)).count == new.count,
            new.filter({ $0.type == .image }).count <= 4 else {
            throw DynamicToolError.invalid("Invalid component count, image count or duplicate ID.")
        }
        for component in new { try component.validate() }
        let newIndices = Dictionary(uniqueKeysWithValues: new.enumerated().map { ($0.element.id, $0.offset) })
        let newRoots = try Self.layoutRoots(new, indices: newIndices)
        if let footer, !newRoots.contains(footer) {
            throw DynamicToolError.invalid("The footer must refer to a root component.")
        }
        let newInputs = Dictionary(uniqueKeysWithValues: new.compactMap { newComponent -> (String, DynamicToolValue)? in
            let id = newComponent.id
            if newComponent.value == nil, let previous = component(id: id), previous.type == newComponent.type,
                let draft = inputs[id], newComponent.accepts(draft) { return (id, draft) }
            return newComponent.defaultInput.map { (id, $0) }
        })
        components = new
        indices = newIndices
        roots = newRoots.filter { $0 != footer }
        self.footer = footer
        inputs = newInputs
    }

    private static func layoutRoots(_ components: [DynamicToolComponent], indices: [String: Int]) throws -> [String] {
        let invalidLayout = DynamicToolError.invalid("Invalid layout: check references, parents, cycles and depth.")
        var nested: Set<String> = []
        for component in components {
            for child in component.children ?? [] {
                guard indices[child] != nil, nested.insert(child).inserted else { throw invalidLayout }
            }
        }
        let roots = components.map(\.id).filter { !nested.contains($0) }
        var count = 0
        func visit(_ id: String, depth: Int) throws {
            guard depth <= 4, let index = indices[id] else { throw invalidLayout }
            count += 1
            for child in components[index].children ?? [] { try visit(child, depth: depth + 1) }
        }
        for id in roots { try visit(id, depth: 1) }
        guard count == components.count else { throw invalidLayout }
        return roots
    }

    private mutating func apply(_ update: DynamicToolUpdate) throws {
        guard let index = indices[update.target] else { throw DynamicToolError.invalid("Unknown update target.") }
        var component = components[index]
        switch update.op {
        case .append:
            guard !update.hasReplacementFields else { throw DynamicToolError.invalid("Invalid append fields.") }
            if component.type == .markdown, let text = update.text, update.rows == nil {
                component.text = (component.text ?? "") + text
            } else if component.isCollection, let rows = update.rows, update.text == nil {
                component.rows = (component.rows ?? []) + rows
            } else {
                throw DynamicToolError.invalid("Append only supports Markdown text or collection rows.")
            }
        case .replace:
            guard update.text != nil || update.rows != nil || update.hasReplacementFields else {
                throw DynamicToolError.invalid("Empty update.")
            }
            if let text = update.text { component.text = text }
            if let rows = update.rows { component.rows = rows }
            if let progress = update.progress { component.progress = progress }
            if let disabled = update.disabled { component.disabled = disabled }
            if let label = update.label { component.label = label }
            if let value = update.value { component.value = value }
            if let options = update.options { component.options = options }
            if let emptyText = update.emptyText { component.emptyText = emptyText }
            if let hasMore = update.hasMore { component.hasMore = hasMore }
            if let metadata = update.metadata { component.metadata = metadata }
            if let image = update.image { component.image = image }
            if let value = update.value {
                inputs[update.target] = value
            } else if update.options != nil, let draft = inputs[update.target], !component.accepts(draft) {
                inputs[update.target] = component.defaultInput
            }
        }
        try component.validate()
        components[index] = component
    }

    private static var invalidRevision: DynamicToolError { .invalid("Invalid view revision.") }
}
