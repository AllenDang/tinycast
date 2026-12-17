import SwiftUI

struct DynamicToolDropTarget: ViewModifier {
    let id: String
    let mode: DynamicToolComponent.DropTarget
    let session: DynamicToolSession
    @State private var targeted = false
    @State private var receiving = false
    @State private var error: String?

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            destination(content.contentShape(Rectangle()))
                .overlay {
                    if targeted, session.canSendActions, !receiving {
                        RoundedRectangle(cornerRadius: Theme.Radius.card)
                            .strokeBorder(Theme.Colors.border)
                            .allowsHitTesting(false)
                    }
                }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private func destination(_ content: some View) -> some View {
        if mode == .imagesAndItems {
            content.dropDestination(for: DynamicToolDropItem.self, action: { items, _ in receiveItems(items) },
                isTargeted: setTargeted)
        } else {
            content.dropDestination(for: URL.self, action: { urls, _ in receive(urls) }, isTargeted: setTargeted)
        }
    }

    private func setTargeted(_ value: Bool) {
        if targeted != value { targeted = value }
    }

    private func receiveItems(_ items: [DynamicToolDropItem]) -> Bool {
        guard !receiving, !items.isEmpty else { return false }
        if items.count == 1, case .component(let drag) = items[0] {
            return session.receiveComponentDrop(drag, target: id)
        }
        let urls = items.compactMap { if case .file(let url) = $0 { url } else { nil } }
        return urls.count == items.count && receive(urls)
    }

    private func receive(_ urls: [URL]) -> Bool {
        guard session.canSendActions, !receiving, let revision = session.state.revision else { return false }
        receiving = true
        error = nil
        Task {
            defer { receiving = false }
            do {
                try await session.receiveImageFiles(urls, id: id, revision: revision)
            } catch {
                if session.state.revision == revision { self.error = error.localizedDescription }
            }
        }
        return true
    }
}
