import AppKit
import SwiftUI

@MainActor
final class AuxWindowController: NSObject, NSWindowDelegate {
    private var windows: [String: AuxWindow] = [:]

    /// Returns `true` when a new window was created, `false` when an existing one was re-raised.
    @discardableResult
    func show<Content: View>(
        id: String, title: String, size: CGSize, seamlessTitleBar: Bool = false, resizable: Bool = false,
        restorationID: String? = nil, onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content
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
            window.onClose = onClose
            if let restorationID { restore(window, id: restorationID) }
            windows[id] = window
        }
        fitToVisibleScreen(window)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, self?.windows[id] === window else { return }
            window.makeKeyAndOrderFront(nil)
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
        window.makeKeyAndOrderFront(nil)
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

private final class AuxWindow: NSWindow {
    var restorationID: String?
    var onClose: (() -> Void)?
    private var onPinChange: ((Bool) -> Void)?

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
        if event.type == .keyDown, !event.isARepeat, isKeyWindow,
            event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
