import Foundation

@MainActor
@Observable
final class DynamicToolRenderNode {
    private(set) var component: DynamicToolComponent?
    private(set) var value: DynamicToolValue?

    init(_ component: DynamicToolComponent, value: DynamicToolValue?) {
        self.component = component
        self.value = value
    }

    func publish(_ component: DynamicToolComponent?, value: DynamicToolValue?) {
        if self.component != component { self.component = component }
        publishValue(value)
    }

    func publishValue(_ value: DynamicToolValue?) {
        if self.value != value { self.value = value }
    }
}

@MainActor
@Observable
final class DynamicToolRenderState {
    private(set) var roots: [String] = []
    private(set) var footer: String?
    private(set) var bodyAlignment: DynamicToolPresentation.BodyAlignment?
    private(set) var followsBottom = false
    private(set) var dialog: DynamicToolDialog?
    private(set) var initialized = false
    @ObservationIgnored private var nodes: [String: DynamicToolRenderNode] = [:]

    func node(_ id: String) -> DynamicToolRenderNode? { nodes[id] }

    func publish(_ graph: DynamicToolViewState) {
        var removed = Set(nodes.keys)
        for component in graph.components {
            let id = component.id
            removed.remove(id)
            if let node = nodes[id] {
                node.publish(component, value: graph.inputs[id])
            } else {
                nodes[id] = DynamicToolRenderNode(component, value: graph.inputs[id])
            }
        }
        for id in removed { nodes.removeValue(forKey: id)?.publish(nil, value: nil) }
        if roots != graph.roots { roots = graph.roots }
        if footer != graph.footer { footer = graph.footer }
        if bodyAlignment != graph.bodyAlignment { bodyAlignment = graph.bodyAlignment }
        if followsBottom != graph.followsBottom { followsBottom = graph.followsBottom }
        if dialog != graph.dialog { dialog = graph.dialog }
        if !initialized { initialized = true }
    }

    func subtree(_ id: String) -> [DynamicToolComponent] {
        guard let node = nodes[id]?.component else { return [] }
        return [node] + node.childIDs.flatMap { subtree($0) }
    }
}
