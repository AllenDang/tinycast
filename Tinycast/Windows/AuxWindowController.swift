import AppKit
import SwiftUI

@MainActor
final class AuxWindowController: NSObject, NSWindowDelegate {
    private var windows: [String: AuxWindow] = [:]
    private var closeShortcutMonitor: Any?
    private var handledCommandQ = false

    isolated deinit { if let closeShortcutMonitor { NSEvent.removeMonitor(closeShortcutMonitor) } }

    /// Returns `true` when a new window was created, `false` when an existing one was re-raised.
    @discardableResult
    func show<Content: View>(
        id: String, title: String, size: CGSize, seamlessTitleBar: Bool = false, resizable: Bool = false,
        restorationID: String? = nil, closesOnCommandQ: Bool = false,
        onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content
    ) -> Bool {
        let window: AuxWindow
        let isNew: Bool
        if let existing = windows[id] {
            window = existing
            isNew = false
        } else {
            isNew = true
            var style: NSWindow.StyleMask = [.titled, .closable]
            if seamlessTitleBar { style.insert(.fullSizeContentView) }
            if resizable { style.formUnion([.resizable, .miniaturizable]) }
            window = AuxWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: style,
                backing: .buffered,
                defer: false
            )
            window.title = title
            if seamlessTitleBar {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = true
            }
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: content())
            hosting.sizingOptions = []
            window.contentView = hosting
            window.delegate = self
            window.center()
            window.restorationID = restorationID
            window.closesOnCommandQ = closesOnCommandQ
            if closesOnCommandQ { installCloseShortcutMonitor() }
            window.onClose = onClose
            if let restorationID { restore(window, id: restorationID) }
            windows[id] = window
        }
        fitToVisibleScreen(window)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.raise()

        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, self?.windows[id] === window else { return }
            window.raise()
        }
        return isNew
    }

    @discardableResult
    func focusExisting() -> Bool {
        guard let window = windows.values.first(where: { $0.isVisible }) ?? windows.values.first
        else { return false }
        fitToVisibleScreen(window)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.raise()
        return true
    }

    func close(id: String) {
        windows[id]?.close()
    }

    func savePlacements() {
        windows.values.forEach(savePlacement)
    }

    func fitWindowsToDisplays() {
        windows.values.forEach(fitToVisibleScreen)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        if let window = notification.object as? AuxWindow { savePlacement(window) }
    }

    private func installCloseShortcutMonitor() {
        guard closeShortcutMonitor == nil else { return }
        closeShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.closeWindowForCommandQ(event) == true }
            return handled ? nil : event
        }
    }

    private func closeWindowForCommandQ(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            event.charactersIgnoringModifiers?.lowercased() == "q" else { return false }
        if event.isARepeat { return handledCommandQ }
        handledCommandQ = false
        var focusedWindow = NSApp.keyWindow
        while let window = focusedWindow {
            if let owner = window as? AuxWindow, owner.closesOnCommandQ {
                handledCommandQ = true
                owner.close()
                return true
            }
            focusedWindow = window.sheetParent ?? window.parent
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? AuxWindow,
            let id = windows.first(where: { $0.value === window })?.key
        else { return }
        savePlacement(window)
        windows.removeValue(forKey: id)
        if windows.isEmpty { NSApp.setActivationPolicy(.accessory) }
        window.onClose?()
    }

    private func restore(_ window: AuxWindow, id: String) {
        let defaults = UserDefaults.standard
        let pinKey = "auxWindow.pinned.\(id)"
        window.installPinControl(isPinned: defaults.bool(forKey: pinKey)) {
            defaults.set($0, forKey: pinKey)
        }
        if let data = defaults.data(forKey: "auxWindow.placement.\(id)"),
            let placement = try? JSONDecoder().decode(AuxWindowPlacement.self, from: data),
            let frame = placement.restoredFrame(on: NSScreen.screens.map(\.auxWindowDisplay))
        {
            window.setFrame(frame, display: false)
        }
    }

    private func savePlacement(_ window: AuxWindow) {
        guard let id = window.restorationID, !window.styleMask.contains(.fullScreen),
            let screen = window.screen ?? NSScreen.primary,
            let placement = AuxWindowPlacement(frame: window.frame, on: screen.auxWindowDisplay),
            let data = try? JSONEncoder().encode(placement)
        else { return }
        UserDefaults.standard.set(data, forKey: "auxWindow.placement.\(id)")
    }

    private func fitToVisibleScreen(_ window: AuxWindow) {
        guard window.restorationID != nil, !window.styleMask.contains(.fullScreen),
            let screen = window.screen ?? NSScreen.primary,
            let frame = AuxWindowPlacement.fitting(window.frame, in: screen.visibleFrame), frame != window.frame
        else { return }
        window.setFrame(frame, display: window.isVisible)
    }
}

private extension NSScreen {
    var auxWindowDisplay: AuxWindowPlacement.Display {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let id = number.flatMap { CGDisplayCreateUUIDFromDisplayID($0.uint32Value)?.takeRetainedValue() }
            .map { CFUUIDCreateString(nil, $0) as String }
        return AuxWindowPlacement.Display(id: id, visibleFrame: visibleFrame)
    }
}

final class AuxWindow: NSWindow {
    weak var modalChild: NSWindow?
    var restorationID: String?
    var closesOnCommandQ = false
    var onClose: (() -> Void)?
    private var onPinChange: ((Bool) -> Void)?

    override var canBecomeKey: Bool { modalChild == nil && super.canBecomeKey }

    func raise() {
        if let modalChild {
            orderFront(nil)
            (modalChild.attachedSheet ?? modalChild).makeKeyAndOrderFront(nil)
        } else {
            makeKeyAndOrderFront(nil)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        guard let modalChild else {
            super.sendEvent(event)
            return
        }
        guard event.type == .leftMouseDown else { return }
        if hitsStandardCloseButton(event) {
            super.sendEvent(event)
        } else if modalChild.isVisible {
            (modalChild.attachedSheet ?? modalChild).makeKeyAndOrderFront(nil)
        }
    }

    private func hitsStandardCloseButton(_ event: NSEvent) -> Bool {
        guard let button = standardWindowButton(.closeButton), button.isEnabled,
            button.window === self, !button.isHiddenOrHasHiddenAncestor else { return false }
        return button.bounds.contains(button.convert(event.locationInWindow, from: nil))
    }

    func installPinControl(isPinned: Bool, onChange: @escaping (Bool) -> Void) {
        onPinChange = onChange
        let button = NSButton(title: "", target: self, action: #selector(togglePin(_:)))
        button.setButtonType(.toggle)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.setAccessibilityIdentifier("aux-window.pin")
        applyPin(isPinned, to: button)
        button.sizeToFit()
        button.setFrameSize(NSSize(width: Theme.Size.menuButton, height: button.frame.height))
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .trailing
        accessory.view = button
        addTitlebarAccessoryViewController(accessory)
    }

    @objc private func togglePin(_ sender: NSButton) {
        guard modalChild == nil else { return }
        let isPinned = sender.state == .on
        applyPin(isPinned, to: sender)
        onPinChange?(isPinned)
    }

    private func applyPin(_ isPinned: Bool, to button: NSButton) {
        let behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications]
        level = isPinned ? .floating : .normal
        if isPinned {
            collectionBehavior.formUnion(behavior)
            hidesOnDeactivate = false
        } else {
            collectionBehavior.subtract(behavior)
        }
        let label = isPinned ? "Unpin Window" : "Pin Window on Top"
        button.state = isPinned ? .on : .off
        button.image = NSImage(systemSymbolName: isPinned ? "pin.fill" : "pin", accessibilityDescription: label)
        button.alternateImage = button.image
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard modalChild == nil else { return false }
        if event.type == .keyDown, !event.isARepeat, isKeyWindow,
            event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
