import AppKit
import SwiftUI

extension View {
    func dynamicToolInitialFocus(_ focus: FocusState<Bool>.Binding, request: (() -> Bool)?) -> some View {
        task {
            guard !Task.isCancelled, request?() == true else { return }
            focus.wrappedValue = true
        }
    }
}

struct DynamicToolTextField: View {
    let label: String
    @Binding var text: String
    let multiline: Bool
    let submit: (() -> Void)?
    var requestInitialFocus: (() -> Bool)?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $text, axis: multiline ? .vertical : .horizontal)
            .lineLimit(multiline ? 3...8 : 1...1)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .dynamicToolInitialFocus($isFocused, request: requestInitialFocus)
            .background {
                if let submit {
                    DynamicToolReturnAction(isFocused: { isFocused }, submit: submit)
                }
            }
    }
}

struct DynamicToolTextEditor: View {
    let label: String
    @Binding var text: String
    let height: CGFloat
    var submit: (() -> Void)?
    var requestInitialFocus: (() -> Bool)?
    @Environment(\.multilineTextAlignment) private var textAlignment
    @FocusState private var isFocused: Bool

    var body: some View {
        let border = RoundedRectangle(cornerRadius: Theme.Radius.card)
        TextEditor(text: $text)
            .font(Theme.Typography.rowTitle)
            .scrollContentBackground(.hidden)
            .focused($isFocused)
            .dynamicToolInitialFocus($isFocused, request: requestInitialFocus)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.md)
            .frame(height: height)
            .background {
                if let submit {
                    DynamicToolReturnAction(isFocused: { isFocused }, submit: submit)
                }
            }
            .background {
                border.fill(Theme.Colors.cardFill)
                    .onTapGesture { isFocused = true }
            }
            .overlay { border.strokeBorder(Theme.Colors.border).allowsHitTesting(false) }
            .overlay(alignment: placeholderAlignment) {
                if text.isEmpty {
                    Text(label)
                        .font(Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .padding(.horizontal, Theme.Size.dynamicToolEditorTextInset + Theme.Spacing.sm)
                        .padding(.top, Theme.Spacing.md)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Text(label))
    }

    private var placeholderAlignment: Alignment {
        switch textAlignment {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }
}

private struct DynamicToolReturnAction: NSViewRepresentable {
    let isFocused: () -> Bool
    let submit: () -> Void

    func makeNSView(context: Context) -> EventScope { EventScope() }

    func updateNSView(_ view: EventScope, context: Context) { view.action = self }

    static func dismantleNSView(_ view: EventScope, coordinator: ()) { view.stopMonitoring() }

    final class EventScope: NSView {
        fileprivate var action: DynamicToolReturnAction?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        fileprivate func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        isolated deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        private func handle(_ event: NSEvent) -> Bool {
            guard event.keyCode == 36 || event.keyCode == 76,
                let action, let window, event.window === window, window.isKeyWindow,
                window.attachedSheet == nil, action.isFocused(),
                let editor = window.firstResponder as? NSTextView, !editor.hasMarkedText() else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers == .shift {
                editor.insertNewlineIgnoringFieldEditor(nil)
            } else if modifiers.isEmpty {
                if !event.isARepeat { action.submit() }
            } else {
                return false
            }
            return true
        }
    }
}
