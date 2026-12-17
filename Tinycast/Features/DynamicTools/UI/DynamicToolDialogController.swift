import AppKit
import Carbon.HIToolbox
import SwiftUI

struct DynamicToolDialogAttachment: NSViewRepresentable {
    let session: DynamicToolSession
    let dialog: DynamicToolDialog?

    func makeNSView(context: Context) -> AttachmentView { AttachmentView() }

    func updateNSView(_ nsView: AttachmentView, context: Context) {
        nsView.controller.update(session: session, dialog: dialog)
    }

    static func dismantleNSView(_ nsView: AttachmentView, coordinator: ()) {
        nsView.controller.attach(to: nil)
    }

    final class AttachmentView: NSView {
        fileprivate let controller = DynamicToolDialogController()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            controller.attach(to: window)
        }
    }
}

@MainActor
private final class DynamicToolDialogController {
    private weak var parent: NSWindow?
    private weak var session: DynamicToolSession?
    private var desiredDialog: DynamicToolDialog?
    private var sheet: DynamicToolSheet?
    private var observers: [NotificationToken] = []
    private var reconcileScheduled = false

    func attach(to window: NSWindow?) {
        guard parent !== window else { return }
        closeSheet()
        observers.removeAll()
        parent = window
        guard let window else { return }
        let center = NotificationCenter.default
        let close = center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.attach(to: nil) }
        }
        observers.append(NotificationToken(close, center: center))
        for name in [NSWindow.didEndSheetNotification, NSWindow.didChangeScreenNotification] {
            let token = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleReconcile() }
            }
            observers.append(NotificationToken(token, center: center))
        }
        scheduleReconcile()
    }

    func update(session: DynamicToolSession, dialog: DynamicToolDialog?) {
        self.session = session
        guard desiredDialog != dialog || (dialog != nil && sheet == nil) else { return }
        desiredDialog = dialog
        scheduleReconcile()
    }

    private func scheduleReconcile() {
        guard !reconcileScheduled else { return }
        reconcileScheduled = true
        Task { [weak self] in
            guard let self else { return }
            reconcileScheduled = false
            reconcile()
        }
    }

    private func reconcile() {
        guard let parent, let session, let dialog = session.presentedDialog else {
            closeSheet()
            return
        }
        let available = (parent.screen ?? NSScreen.main)?.visibleFrame.size
        let inset = Theme.Spacing.xxl * 2
        let size = CGSize(width: min(CGFloat(dialog.width), available.map { max(1, $0.width - inset) } ?? .infinity),
            height: min(CGFloat(dialog.height), available.map { max(1, $0.height - inset) } ?? .infinity))
        if let sheet, sheet.dialogID == dialog.id {
            sheet.title = dialog.title
            if sheet.contentView?.frame.size != size { sheet.setContentSize(size) }
            return
        }
        closeSheet()
        guard parent.attachedSheet == nil else { return }
        let window = DynamicToolSheet(dialogID: dialog.id, size: size)
        window.title = dialog.title
        let hosted = NSHostingView(rootView: DynamicToolView(session: session, dialogID: dialog.id) { [weak self] in
            self?.dismiss(id: dialog.id)
        })
        hosted.sizingOptions = []
        window.contentView = hosted
        window.dismiss = { [weak self] in self?.dismiss(id: dialog.id) }
        sheet = window
        parent.beginSheet(window)
    }

    private func dismiss(id: String) {
        guard sheet?.dialogID == id, sheet?.attachedSheet == nil else { return }
        session?.dismissDialog(id: id)
        closeSheet()
    }

    private func closeSheet() {
        guard let sheet else { return }
        self.sheet = nil
        if let child = sheet.attachedSheet {
            sheet.endSheet(child, returnCode: .cancel)
            child.orderOut(nil)
        }
        sheet.sheetParent?.endSheet(sheet)
        sheet.orderOut(nil)
    }
}

private final class DynamicToolSheet: NSWindow {
    let dialogID: String
    var dismiss: (() -> Void)?

    init(dialogID: String, size: CGSize) {
        self.dialogID = dialogID
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape, let dismiss {
            if !event.isARepeat { dismiss() }
            return
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            event.charactersIgnoringModifiers == "w", let dismiss {
            if !event.isARepeat { dismiss() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
