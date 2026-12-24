import AppKit
import SwiftUI

@main
struct DynamicToolReturnTest {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = FixtureWindow(contentRect: NSRect(x: 20, y: 20, width: 400, height: 120),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        Task { @MainActor in
            for sized in [false, true] { await checkEditor(in: window, sized: sized) }
            print("Initial focus, native Return, Shift+Return, repeat, and marked-text checks passed.")
            exit(0)
        }
        app.run()
    }

    @MainActor
    private static func checkEditor(in window: NSWindow, sized: Bool) async {
        let model = Model()
        window.contentView = NSHostingView(rootView: Fixture(model: model, sized: sized))
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        try? await Task.sleep(for: .milliseconds(150))
        model.showEditor = true
        try? await Task.sleep(for: .milliseconds(150))
        guard let editor = window.firstResponder as? NSTextView else {
            fatalError("Editor did not gain initial focus without clicking (sized: \(sized)).")
        }
        editor.moveToEndOfDocument(nil)
        await press(in: window, flags: .shift)
        precondition(model.draft == "first\n" && model.submissions.isEmpty, "Shift+Return inserts a newline only.")
        editor.insertText("second", replacementRange: editor.selectedRange())
        await press(in: window)
        precondition(model.submissions == ["first\nsecond"], "Return submits the complete draft.")
        await press(in: window, repeated: true)
        precondition(model.submissions.count == 1, "Key repeat must not submit.")
        editor.setMarkedText("候", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: editor.selectedRange())
        precondition(editor.hasMarkedText())
        await press(in: window)
        precondition(model.submissions.count == 1, "IME confirmation must not submit.")
        editor.unmarkText()
        await press(in: window, flags: .numericPad, keyCode: 76)
        precondition(model.submissions.count == 2, "Keypad Enter submits too.")
        window.makeFirstResponder(nil)
        await press(in: window)
        precondition(model.submissions.count == 2, "Return outside an editor must not submit.")
        model.editorIdentity += 1
        try? await Task.sleep(for: .milliseconds(150))
        precondition(window.firstResponder as? NSTextView == nil, "Remount must not reacquire initial focus.")
    }

    @MainActor
    private static func press(
        in window: NSWindow, flags: NSEvent.ModifierFlags = [], repeated: Bool = false, keyCode: UInt16 = 36
    ) async {
        let characters = keyCode == 76 ? "\u{3}" : "\r"
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: repeated, keyCode: keyCode)!, atStart: false)
        try? await Task.sleep(for: .milliseconds(100))
    }

    private final class FixtureWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    @Observable final class Model {
        var draft = "first"
        var submissions: [String] = []
        var showEditor = false
        var editorIdentity = 0
        private var pendingFocus = true

        func submit() { submissions.append(draft) }

        func requestInitialFocus() -> Bool {
            guard pendingFocus else { return false }
            pendingFocus = false
            return true
        }
    }

    private struct Fixture: View {
        @Bindable var model: Model
        let sized: Bool

        var body: some View {
            VStack {
                if model.showEditor {
                    editor.id(model.editorIdentity)
                } else {
                    Text("Waiting for the tool…")
                }
            }
        }

        @ViewBuilder private var editor: some View {
            if sized {
                DynamicToolTextEditor(label: "Draft", text: $model.draft, height: 76, submit: model.submit,
                    requestInitialFocus: model.requestInitialFocus)
            } else {
                DynamicToolTextField(label: "Draft", text: $model.draft, multiline: true, submit: model.submit,
                    requestInitialFocus: model.requestInitialFocus)
            }
        }
    }
}
