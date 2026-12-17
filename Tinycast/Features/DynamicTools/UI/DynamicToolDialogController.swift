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
            controller.attach(to: window as? AuxWindow)
        }
    }
}

@MainActor
private final class DynamicToolDialogController: NSObject, NSWindowDelegate {
    private weak var parent: AuxWindow?
    private weak var session: DynamicToolSession?
    private var desiredDialog: DynamicToolDialog?
    private var dialogWindow: DynamicToolDialogWindow?
    private weak var ownerResponder: NSResponder?
    private var observers: [NotificationToken] = []
    private var reconcileScheduled = false

    func attach(to window: AuxWindow?) {
        guard parent !== window else { return }
        closeDialog(restoreFocus: false)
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
        guard desiredDialog != dialog || (dialog != nil && dialogWindow == nil) else { return }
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
            closeDialog(restoreFocus: true)
            return
        }
        let screen = (parent.screen ?? NSScreen.main)?.visibleFrame
        if let dialogWindow, dialogWindow.dialogID == dialog.id {
            dialogWindow.update(dialog, on: screen)
            return
        }
        guard parent.attachedSheet == nil else { return }
        let focusDialog = parent.isKeyWindow || dialogWindow?.ownsKeyFocus == true
        if dialogWindow == nil { ownerResponder = parent.firstResponder }
        detachDialog()

        let window = DynamicToolDialogWindow(dialogID: dialog.id, title: dialog.title,
            size: DynamicToolDialogWindow.contentSize(for: dialog, on: screen), resizable: dialog.resizable == true)
        let hosted = NSHostingView(rootView: DynamicToolView(session: session, dialogID: dialog.id))
        hosted.sizingOptions = []
        window.contentView = hosted
        window.delegate = self
        dialogWindow = window
        window.present(ownedBy: parent, on: screen, key: focusDialog)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let dialogWindow, sender === dialogWindow, dialogWindow.attachedSheet == nil else { return false }
        session?.dismissDialog(id: dialogWindow.dialogID)
        closeDialog(restoreFocus: true)
        return false
    }

    private func closeDialog(restoreFocus: Bool) {
        let returnToOwner = restoreFocus && dialogWindow?.ownsKeyFocus == true
        detachDialog()
        if returnToOwner, NSApp.isActive, let parent, parent.isVisible, !parent.isMiniaturized {
            if let ownerResponder, parent.firstResponder !== ownerResponder {
                parent.makeFirstResponder(ownerResponder)
            }
            parent.makeKey()
        }
        ownerResponder = nil
    }

    private func detachDialog() {
        guard let dialogWindow else { return }
        self.dialogWindow = nil
        dialogWindow.delegate = nil
        dialogWindow.closeOwnedWindow()
    }
}

final class DynamicToolDialogWindow: NSWindow {
    private static let nativeStyle: NSWindow.StyleMask = [.titled, .closable]

    let dialogID: String

    init(dialogID: String, title: String, size: CGSize, resizable: Bool = false) {
        self.dialogID = dialogID
        super.init(contentRect: NSRect(origin: .zero, size: size),
            styleMask: Self.style(resizable: resizable), backing: .buffered, defer: false)
        self.title = title
        tabbingMode = .disallowed
        collectionBehavior.insert(.fullScreenAuxiliary)
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        if resizable { setResizeMinimum(for: size) }
    }

    override var canBecomeMain: Bool { false }

    var ownsKeyFocus: Bool { isKeyWindow || attachedSheet?.isKeyWindow == true }

    private static func style(resizable: Bool) -> StyleMask {
        resizable ? nativeStyle.union(.resizable) : nativeStyle
    }

    private func setResizeMinimum(for size: CGSize) {
        contentMinSize = CGSize(width: min(size.width, CGFloat(DynamicToolDialog.widthRange.lowerBound)),
            height: min(size.height, CGFloat(DynamicToolDialog.heightRange.lowerBound)))
    }

    func update(_ dialog: DynamicToolDialog, on screen: CGRect?) {
        if title != dialog.title { title = dialog.title }
        let resizable = dialog.resizable == true
        if styleMask.contains(.resizable) != resizable {
            styleMask = Self.style(resizable: resizable)
            if resizable {
                setResizeMinimum(for: contentRect(forFrameRect: frame).size)
            } else {
                contentMinSize = .zero
            }
        }
        guard !resizable else { return }
        let size = Self.contentSize(for: dialog, on: screen)
        if contentRect(forFrameRect: frame).size != size { setContentSize(size) }
        fitFrame(to: screen)
    }

    static func contentSize(for dialog: DynamicToolDialog, on screen: CGRect?) -> CGSize {
        guard let screen else { return CGSize(width: dialog.width, height: dialog.height) }
        let chrome = frameRect(forContentRect: .zero, styleMask: style(resizable: dialog.resizable == true)).size
        let inset = 2 * Theme.Spacing.xxl
        return CGSize(width: min(CGFloat(dialog.width), max(1, screen.width - inset - chrome.width)),
            height: min(CGFloat(dialog.height), max(1, screen.height - inset - chrome.height)))
    }

    func present(ownedBy owner: AuxWindow, on screen: CGRect?, key: Bool) {
        setFrameOrigin(CGPoint(x: owner.frame.midX - frame.width / 2, y: owner.frame.midY - frame.height / 2))
        fitFrame(to: screen)
        level = owner.level
        owner.modalChild = self
        owner.addChildWindow(self, ordered: .above)
        if key {
            makeKeyAndOrderFront(nil)
        } else if owner.isVisible && !owner.isMiniaturized {
            orderFront(nil)
        }
    }

    func fitFrame(to screen: CGRect?) {
        guard let screen, !screen.contains(frame) else { return }
        setFrameOrigin(CGPoint(x: max(screen.minX, min(frame.minX, screen.maxX - frame.width)),
            y: max(screen.minY, min(frame.minY, screen.maxY - frame.height))))
    }

    func closeOwnedWindow() {
        if let child = attachedSheet {
            endSheet(child, returnCode: .cancel)
            child.orderOut(nil)
        }
        if let owner = parent as? AuxWindow {
            if owner.modalChild === self { owner.modalChild = nil }
            owner.removeChildWindow(self)
        }
        close()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape {
            if !event.isARepeat { performClose(nil) }
            return
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            event.charactersIgnoringModifiers == "w" {
            if !event.isARepeat { performClose(nil) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
