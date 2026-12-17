import AppKit

@main
struct DynamicToolDialogLayoutTest {
    @MainActor
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        app.appearance = NSAppearance(named: .darkAqua)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let owner = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 400),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        owner.title = "Tool owner"
        owner.isReleasedWhenClosed = false
        owner.center()
        owner.orderFrontRegardless()

        let size = CGSize(width: 400, height: 240)
        let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        sheet.title = "Dialog preview"
        sheet.isReleasedWhenClosed = false
        addContent(to: sheet)
        owner.beginSheet(sheet, completionHandler: nil)
        settle()
        precondition(sheet.sheetParent === owner && sheet.standardWindowButton(.closeButton) == nil)
        try capture(sheet, to: directory.appendingPathComponent("native-dialog-sheet.png"))
        owner.endSheet(sheet)
        sheet.orderOut(nil)
        settle()

        let dialog = DynamicToolDialogWindow(dialogID: "fixture", title: "Dialog preview", size: size)
        addContent(to: dialog)
        dialog.present(ownedBy: owner, on: owner.screen?.visibleFrame, key: false)
        settle()
        precondition(dialog.parent === owner && owner.childWindows?.contains(dialog) == true)
        precondition(dialog.sheetParent == nil && owner.attachedSheet == nil)
        precondition(!owner.canBecomeKey && dialog.canBecomeKey && !dialog.canBecomeMain)
        precondition(dialog.title == "Dialog preview" && dialog.titleVisibility == .visible)
        precondition(!dialog.styleMask.contains(.resizable))
        precondition(dialog.frame.height > size.height && dialog.contentView?.frame.size == size)
        guard let close = dialog.standardWindowButton(.closeButton), close.window === dialog,
            close.isEnabled, !close.isHiddenOrHasHiddenAncestor else {
            fatalError("Expected the native close button in the owned dialog titlebar")
        }
        try capture(dialog, to: directory.appendingPathComponent("native-dialog-owned-window.png"))
        dialog.closeOwnedWindow()
        precondition(owner.modalChild == nil && owner.canBecomeKey && dialog.parent == nil)
        owner.close()
        print("AppKit static comparison: sheet has no titlebar/close button; owned dialog has both. Owner key eligibility restored on detach.")
    }

    @MainActor
    private static func addContent(to window: NSWindow) {
        let caption = NSTextField(labelWithString: "Static dialog content · no custom title or Close button")
        caption.frame = NSRect(x: 24, y: 90, width: 360, height: 22)
        window.contentView?.addSubview(caption)
    }

    @MainActor
    private static func capture(_ window: NSWindow, to url: URL) throws {
        guard let frame = window.contentView?.superview else { fatalError("Missing window frame view") }
        frame.layoutSubtreeIfNeeded()
        guard let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { fatalError("Missing bitmap") }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Missing PNG") }
        try png.write(to: url)
    }

    @MainActor
    private static func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
    }
}
