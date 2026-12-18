import AppKit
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

    private func destination(_ content: some View) -> some View {
        content.overlay {
            DynamicToolNativeDropDestination(mode: mode, canReceive: session.canSendActions && !receiving,
                onTargeted: setTargeted, onDrop: receiveItems)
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

private struct DynamicToolNativeDropDestination: NSViewRepresentable {
    let mode: DynamicToolComponent.DropTarget
    let canReceive: Bool
    let onTargeted: (Bool) -> Void
    let onDrop: ([DynamicToolDropItem]) -> Bool

    func makeNSView(context: Context) -> DropView { DropView() }

    func updateNSView(_ view: DropView, context: Context) {
        view.configure(self)
    }

    final class DropView: NSView {
        private var destination: DynamicToolNativeDropDestination?

        func configure(_ destination: DynamicToolNativeDropDestination) {
            let changed = self.destination?.mode != destination.mode
            self.destination = destination
            if changed {
                unregisterDraggedTypes()
                let fileTypes: [NSPasteboard.PasteboardType] = [.fileURL, .URL]
                registerForDraggedTypes(destination.mode == .imagesAndItems ? fileTypes + [.componentDrag] : fileTypes)
            }
        }

        // AppKit routes registered drops separately from mouse hit testing.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

        override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
            let accepts = acceptsDrag(sender)
            destination?.onTargeted(accepts)
            return accepts ? .copy : []
        }

        override func draggingExited(_ sender: (any NSDraggingInfo)?) { destination?.onTargeted(false) }

        override func draggingEnded(_ sender: any NSDraggingInfo) { destination?.onTargeted(false) }

        override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            guard acceptsDrag(sender) else { return false }
            sender.animatesToDestination = false
            return true
        }

        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            destination?.onTargeted(false)
            guard let destination, let items = sender.draggingPasteboard.pasteboardItems else { return false }
            let allowsComponent = destination.mode == .imagesAndItems && sender.draggingSource != nil
            let payload = items.compactMap { item in
                decode(item, allowsComponent: allowsComponent)
            }
            return payload.count == items.count && destination.onDrop(payload)
        }

        private func acceptsDrag(_ sender: any NSDraggingInfo) -> Bool {
            destination?.canReceive == true && sender.draggingSourceOperationMask.contains(.copy)
        }

        private func decode(_ item: NSPasteboardItem, allowsComponent: Bool) -> DynamicToolDropItem? {
            if item.types.contains(.componentDrag) {
                guard allowsComponent, let data = item.data(forType: .componentDrag),
                    let drag = DynamicToolComponentDrag(pasteboardData: data) else { return nil }
                return .component(drag)
            }
            guard let string = item.string(forType: .fileURL) ?? item.string(forType: .URL),
                let url = URL(string: string) else { return nil }
            return .file(url)
        }
    }
}
