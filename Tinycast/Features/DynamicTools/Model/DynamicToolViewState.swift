import Foundation

struct DynamicToolViewState {
    static let maximumInput = 8 * 1024

    private(set) var revision: Int?
    private(set) var structureRevision: Int?
    private(set) var components: [DynamicToolComponent] = []
    private(set) var inputs: [String: DynamicToolValue] = [:]
    private(set) var roots: [String] = []
    private(set) var followsBottom = false
    private(set) var footer: String?
    private(set) var bodyAlignment: DynamicToolPresentation.BodyAlignment?
    private(set) var dialog: DynamicToolDialog?
    private(set) var dialogComponentIDs: Set<String> = []
    private var sizes: [String: Int] = [:]
    private var presentation = DynamicToolPresentation()
    private var indices: [String: Int] = [:]
    private var maskDraft: (id: String, source: DynamicToolMaskSource, value: DynamicToolValue)?
    private var initialFocus: String?

    func component(id: String) -> DynamicToolComponent? { indices[id].map { components[$0] } }

    mutating func takeInitialFocus(for id: String) -> Bool {
        guard initialFocus == id else { return false }
        initialFocus = nil
        return true
    }

    private func canInitiallyFocus(_ id: String) -> Bool {
        guard dialog == nil, let component = component(id: id), component.disabled != true else { return false }
        switch component.type {
        case .text, .multiline, .search, .password: return true
        default: return false
        }
    }

    mutating func edit(_ value: DynamicToolValue, id: String) -> Bool {
        guard let component = component(id: id), component.type != .imageMask, component.disabled != true,
            component.acceptsDraft(value), inputs[id] != value else { return false }
        inputs[id] = value
        return true
    }

    mutating func recordMask(_ path: String, id: String, source: DynamicToolMaskSource) -> Bool {
        guard maskDraft?.id == id, maskDraft?.source == source else { return false }
        let value = DynamicToolValue.text(path)
        guard path.isEmpty || DynamicToolLocalPath.isValid(path), maskDraft?.value != value else { return false }
        maskDraft?.value = value
        guard !dialogComponentIDs.contains(id), component(id: id)?.type == .imageMask else { return false }
        inputs[id] = value
        return true
    }

    func changeEvent(component id: String) -> DynamicToolEvent? {
        guard let component = component(id: id), component.type == .search || component.notifyOnChange == true else { return nil }
        return event(.change, source: id)
    }

    func activationEvent(component id: String, row: String? = nil) -> DynamicToolEvent? {
        guard let component = component(id: id) else { return nil }
        if component.isActivatable, row == nil, component.type != .image || component.hasImage {
            return event(.activate, source: id)
        }
        if component.isCollection, let row, component.rows?.contains(where: { $0.id == row }) == true {
            return event(.select, source: id, row: row)
        }
        return nil
    }

    func accessoryActivationEvent(_ accessoryID: String, imageID: String, revision: Int) -> DynamicToolEvent? {
        guard self.revision == revision, let image = component(id: imageID), image.type == .image,
            image.disabled != true, image.hasImage, image.accessoryAction?.id == accessoryID else { return nil }
        return event(.activate, source: accessoryID)
    }

    func loadMoreEvent(component id: String) -> DynamicToolEvent? {
        guard let component = component(id: id), component.isCollection, component.hasMore == true else { return nil }
        return event(.loadMore, source: id)
    }

    func imageFilesEvent(paths: [String], component id: String, revision: Int) -> DynamicToolEvent? {
        guard self.revision == revision, component(id: id)?.dropTarget != nil, !paths.isEmpty,
            DynamicToolFileSelection.images.accepts(.paths(paths)) else { return nil }
        var action = event(.drop, source: id)
        action?.paths = paths
        return action
    }

    func componentDrag(source: String, sessionID: UUID) -> DynamicToolComponentDrag? {
        guard let revision, let structureRevision, let component = component(id: source), component.type == .image,
            component.hasImage, component.draggable == true, component.disabled != true else { return nil }
        return DynamicToolComponentDrag(sessionID: sessionID, source: source, revision: revision, structureRevision: structureRevision)
    }

    func componentDropEvent(_ drag: DynamicToolComponentDrag, target: String, sessionID: UUID) -> DynamicToolEvent? {
        guard component(id: target)?.dropTarget == .imagesAndItems,
            componentDrag(source: drag.source, sessionID: sessionID) == drag else { return nil }
        var drop = event(.drop, source: target)
        drop?.dragSource = drag.source
        return drop
    }

    func dialogDismissalEvent(id: String) -> DynamicToolEvent? {
        guard let revision, dialog?.id == id else { return nil }
        return DynamicToolEvent(type: .dismissDialog, revision: revision, structureRevision: structureRevision, source: id)
    }

    private func event(_ kind: DynamicToolEvent.Kind, source: String, row: String? = nil) -> DynamicToolEvent? {
        guard let revision, component(id: source)?.disabled != true else { return nil }
        let values = kind == .activate ? inputs : inputs.filter { component(id: $0.key)?.type != .password }
        return DynamicToolEvent(type: kind, revision: revision, structureRevision: structureRevision, source: source, row: row, values: values)
    }

    mutating func apply(_ message: DynamicToolMessage, permitsPath: (String) -> Bool = { _ in false }) throws {
        var candidate = self
        switch message {
        case .malformedTransaction(_, let reason): throw DynamicToolError.invalid(reason)
        case .snapshot(let components, let presentation):
            guard revision == nil else { throw DynamicToolError.invalid("The v3 snapshot is initialization only.") }
            try candidate.replaceGraph(components, presentation: presentation, valueWrites: [], permitsPath: permitsPath)
            if let id = presentation.initialFocus {
                guard candidate.canInitiallyFocus(id) else {
                    throw DynamicToolError.invalid("Initial focus requires an enabled text input and no open dialog.")
                }
                candidate.initialFocus = id
            }
            candidate.revision = 1
            candidate.structureRevision = 1
        case .transaction(_, let base, let operations, let presentation):
            guard let revision, base == revision, revision < Int.max else {
                throw DynamicToolError.invalid("Transaction baseRevision does not match the current revision.")
            }
            guard presentation?.initialFocus == nil else {
                throw DynamicToolError.invalid("Initial focus can only be specified in a snapshot.")
            }
            guard operations.count <= 96, !operations.isEmpty || presentation != nil else {
                throw DynamicToolError.invalid("Expected up to 96 operations or a replacement presentation.")
            }
            let (nodes, writes) = try applyOperations(operations)
            try candidate.replaceGraph(nodes, presentation: presentation ?? self.presentation,
                valueWrites: writes, permitsPath: permitsPath)
            if let id = initialFocus, !candidate.canInitiallyFocus(id) { candidate.initialFocus = nil }
            candidate.revision = revision + 1
            if !hasSameStructure(as: candidate) { candidate.structureRevision = (structureRevision ?? 0) + 1 }
        }
        self = candidate
    }

    private func hasSameStructure(as candidate: Self) -> Bool {
        guard roots == candidate.roots, footer == candidate.footer, dialog?.id == candidate.dialog?.id,
            dialog?.roots == candidate.dialog?.roots, dialog?.footer == candidate.dialog?.footer,
            dialog?.apply == candidate.dialog?.apply, dialog?.fillRoot == candidate.dialog?.fillRoot,
            components.count == candidate.components.count else { return false }
        return components.allSatisfy { node in
            guard let next = candidate.component(id: node.id) else { return false }
            return node.type == next.type && node.childIDs == next.childIDs && node.accessoryAction?.id == next.accessoryAction?.id
        }
    }

    private func applyOperations(_ operations: [DynamicToolOperation]) throws -> ([DynamicToolComponent], Set<String>) {
        var order = components.map(\.id)
        var nodes = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0) })
        var writes = Set<String>()
        var removed = Set<String>()
        for operation in operations {
            let id = operation.target
            if operation.writesValue { writes.insert(id) }
            if let node = operation.node {
                guard !removed.contains(id) else { throw DynamicToolError.invalid("Cannot re-add a removed ID in the same transaction.") }
                if nodes[id] == nil { order.append(id) }
                nodes[id] = node
                continue
            }
            guard var node = nodes[id] else { throw DynamicToolError.invalid("Unknown operation target: \(id)") }
            switch operation.kind {
            case .remove:
                nodes[id] = nil
                removed.insert(id)
                continue
            case .set: node = try operation.replacingFields(of: node)
            case .append:
                if node.type == .markdown, let text = operation.text, operation.rows == nil {
                    node.text = (node.text ?? "") + text
                } else if node.isCollection, let rows = operation.rows, operation.text == nil {
                    node.rows = (node.rows ?? []) + rows
                } else {
                    throw DynamicToolError.invalid("Append needs Markdown text or collection rows.")
                }
            case .put: throw DynamicToolError.invalid("Put requires a node.")
            }
            nodes[id] = node
        }
        return (order.compactMap { nodes[$0] }, writes)
    }

    private mutating func replaceGraph(
        _ new: [DynamicToolComponent], presentation: DynamicToolPresentation,
        valueWrites: Set<String>, permitsPath: (String) -> Bool
    ) throws {
        let footer = presentation.footer
        let dialog = presentation.dialog
        let ids = new.map(\.id) + new.compactMap { $0.accessoryAction?.id } + [dialog?.id].compactMap { $0 }
        guard (1...96).contains(new.count), Set(ids).count == ids.count,
            new.filter({ $0.type == .image }).count <= 13,
            new.filter({ $0.type == .filePicker }).count <= 4,
            new.filter({ $0.type == .imageMask }).count <= 1 else {
            throw DynamicToolError.invalid("Invalid component count or duplicate ID.")
        }
        var newSizes: [String: Int] = [:]
        let encoder = JSONEncoder()
        for component in new {
            guard !component.isHostInput || !valueWrites.contains(component.id) else {
                throw DynamicToolError.invalid("Host-owned input values cannot be set by a transaction.")
            }
            if self.component(id: component.id) == component, let size = sizes[component.id] {
                newSizes[component.id] = size
                continue
            }
            try component.validate()
            for path in [component.imageSource?.path, component.maskSource?.path].compactMap({ $0 }) {
                guard permitsPath(path) else { throw DynamicToolError.invalid("Image source is not staged or approved by this session.") }
            }
            newSizes[component.id] = try encoder.encode(component).count
        }
        guard newSizes.values.reduce(0, +) <= 8 * 1024 * 1024 else {
            throw DynamicToolError.invalid("The accumulated graph exceeds 8 MiB.")
        }
        let newIndices = Dictionary(uniqueKeysWithValues: new.enumerated().map { ($0.element.id, $0.offset) })
        let newRoots = try Self.layoutRoots(new, indices: newIndices)
        if let footer, !newRoots.contains(footer) {
            throw DynamicToolError.invalid("The footer must refer to a root component.")
        }
        let modalIDs = try Self.dialogComponents(dialog, roots: newRoots, footer: footer, components: new, indices: newIndices)
        if let mask = new.first(where: { $0.type == .imageMask && !modalIDs.contains($0.id) }),
            let source = mask.maskSource, maskDraft?.id != mask.id || maskDraft?.source != source {
            maskDraft = (mask.id, source, .text(""))
        }
        let newInputs = Dictionary(uniqueKeysWithValues: new.compactMap { newComponent -> (String, DynamicToolValue)? in
            let id = newComponent.id
            if newComponent.type == .imageMask { return (id, modalIDs.contains(id) ? .text("") : maskDraft?.value ?? .text("")) }
            if !valueWrites.contains(id), let previous = component(id: id), previous.type == newComponent.type,
                previous.selection == newComponent.selection,
                let draft = inputs[id], newComponent.acceptsDraft(draft) { return (id, draft) }
            return newComponent.defaultInput.map { (id, $0) }
        })
        components = new
        indices = newIndices
        roots = newRoots.filter { $0 != footer && !modalIDs.contains($0) }
        self.footer = footer
        self.dialog = dialog
        dialogComponentIDs = modalIDs
        inputs = newInputs
        sizes = newSizes
        self.presentation = presentation
        followsBottom = presentation.followBottom ?? false
        bodyAlignment = presentation.bodyAlignment
    }

    private static func dialogComponents(
        _ dialog: DynamicToolDialog?, roots: [String], footer: String?,
        components: [DynamicToolComponent], indices: [String: Int]
    ) throws -> Set<String> {
        guard let dialog else { return [] }
        let invalid = DynamicToolError.invalid("Invalid dialog: check its ID, size, roots, footer, and apply button.")
        guard dialog.isValid, dialog.rootIDs.allSatisfy({ $0 != footer && roots.contains($0) }) else { throw invalid }
        var ids: Set<String> = []
        func visit(_ id: String) {
            guard let index = indices[id] else { return }
            ids.insert(id)
            for child in components[index].childIDs { visit(child) }
        }
        for id in dialog.rootIDs { visit(id) }
        if let apply = dialog.apply {
            guard ids.contains(apply), let index = indices[apply], components[index].type == .button else { throw invalid }
        }
        return ids
    }

    private static func layoutRoots(_ components: [DynamicToolComponent], indices: [String: Int]) throws -> [String] {
        let invalidLayout = DynamicToolError.invalid("Invalid layout: check references, parents, cycles and depth.")
        var nested: Set<String> = []
        for component in components {
            for child in component.childIDs {
                guard indices[child] != nil, nested.insert(child).inserted else { throw invalidLayout }
            }
        }
        let roots = components.map(\.id).filter { !nested.contains($0) }
        var count = 0
        func visit(_ id: String, depth: Int) throws {
            guard depth <= 4, let index = indices[id] else { throw invalidLayout }
            count += 1
            for child in components[index].childIDs { try visit(child, depth: depth + 1) }
        }
        for id in roots { try visit(id, depth: 1) }
        guard count == components.count else { throw invalidLayout }
        return roots
    }

}
