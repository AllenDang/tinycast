import SwiftUI

private struct DynamicToolStackFocusKey: FocusedValueKey {
    typealias Value = [String]
}

private extension FocusedValues {
    var dynamicToolStackPath: [String]? {
        get { self[DynamicToolStackFocusKey.self] }
        set { self[DynamicToolStackFocusKey.self] = newValue }
    }
}

struct DynamicToolStackScope {
    let path: [String]
    let revealed: Bool
    let accessibilityID: String?
    let accessibilityFocus: AccessibilityFocusState<String?>.Binding
}

private struct DynamicToolStackScopeKey: EnvironmentKey {
    static var defaultValue: DynamicToolStackScope? { nil }
}

extension EnvironmentValues {
    var dynamicToolStackScope: DynamicToolStackScope? {
        get { self[DynamicToolStackScopeKey.self] }
        set { self[DynamicToolStackScopeKey.self] = newValue }
    }
}

struct DynamicToolStackAXTarget: ViewModifier {
    let id: String
    var active = true
    @Environment(\.dynamicToolStackScope) private var scope

    func body(content: Content) -> some View {
        if active, let scope {
            content.accessibilityFocused(scope.accessibilityFocus, equals: id)
        } else {
            content
        }
    }
}

struct DynamicToolStack<Content: View>: View {
    let id: String
    let size: CGSize
    let layers: [DynamicToolComponent.Layer]
    let accessibilityIDs: Set<String>
    let isInteractive: (String) -> Bool
    @ViewBuilder let content: (String) -> Content
    @Environment(\.dynamicToolStackScope) private var parent
    @FocusedValue(\.dynamicToolStackPath) private var keyboardPath
    @FocusState private var keyboardFocused: Bool
    @AccessibilityFocusState private var accessibilityFocus: String?
    @State private var hovering = false

    var body: some View {
        let path = (parent?.path ?? []) + [id]
        let axID = parent == nil ? accessibilityFocus : parent?.accessibilityID
        let binding = parent?.accessibilityFocus ?? $accessibilityFocus
        let revealed = hovering || keyboardFocused || keyboardPath?.contains(id) == true
            || axID.map { accessibilityIDs.contains($0) } == true
        let scope = DynamicToolStackScope(path: path, revealed: revealed, accessibilityID: axID, accessibilityFocus: binding)
        DynamicToolStackFrame(size: size, layers: layers, revealed: revealed, isInteractive: isInteractive, content: content)
            .environment(\.dynamicToolStackScope, scope)
            .focusable(layers.contains { $0.reveal == .hover })
            .focused($keyboardFocused)
            .focusedValue(\.dynamicToolStackPath, path)
            .accessibilityElement(children: .contain)
            .accessibilityFocused(binding, equals: id)
            .contentShape(Rectangle())
            .onHover { value in if hovering != value { hovering = value } }
    }
}

struct DynamicToolStackFrame<Content: View>: View {
    let size: CGSize
    let layers: [DynamicToolComponent.Layer]
    let revealed: Bool
    let isInteractive: (String) -> Bool
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        ZStack {
            ForEach(layers) { layer in
                let anchor = layer.anchor ?? .center
                let visible = layer.reveal == nil || revealed
                let positioned = content(layer.id)
                    .fixedSize(horizontal: false, vertical: anchor != .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: anchor.alignment)
                reveal(positioned, layer: layer, visible: visible)
                    .allowsHitTesting(visible && isInteractive(layer.id))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func reveal(_ content: some View, layer: DynamicToolComponent.Layer, visible: Bool) -> some View {
        if layer.reveal == .hover {
            content.visualEffect { view, _ in view.opacity(visible ? 1 : 0) }
        } else {
            content
        }
    }
}

private extension DynamicToolComponent.Layer.Anchor {
    var alignment: Alignment {
        switch self {
        case .center, .fill: .center
        case .topLeading: .topLeading
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }
}
