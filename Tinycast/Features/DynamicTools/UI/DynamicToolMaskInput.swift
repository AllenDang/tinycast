import AppKit
import SwiftUI

struct DynamicToolMaskInput: NSViewRepresentable {
    let cursor: NSCursor
    let enabled: Bool
    let onWheel: (CGFloat, CGPoint) -> Void
    let beginPan: () -> Void
    let onPan: (CGSize) -> Void
    let onKey: (NSEvent) -> Bool

    func makeNSView(context: Context) -> InputView { InputView() }

    func updateNSView(_ view: InputView, context: Context) {
        let changed = view.input?.cursor !== cursor || view.input?.enabled != enabled
        view.input = self
        if changed { view.window?.invalidateCursorRects(for: view) }
    }

    static func dismantleNSView(_ view: InputView, coordinator: ()) { view.stopMonitoring() }

    final class InputView: NSView {
        fileprivate var input: DynamicToolMaskInput?
        private var monitor: Any?
        private var panPoint: CGPoint?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func resetCursorRects() {
            if let input, input.enabled { addCursorRect(visibleRect, cursor: input.cursor) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            let events: NSEvent.EventTypeMask = [.keyDown, .scrollWheel, .otherMouseDown, .otherMouseDragged, .otherMouseUp]
            monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                return handled ? nil : event
            }
        }

        fileprivate func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            panPoint = nil
        }

        isolated deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        private func handle(_ event: NSEvent) -> Bool {
            guard let input, input.enabled, let window, event.window === window, window.isKeyWindow,
                window.attachedSheet == nil else {
                panPoint = nil
                return false
            }
            if event.type == .keyDown { return input.onKey(event) }
            let point = convert(event.locationInWindow, from: nil)
            if event.type == .scrollWheel {
                guard visibleRect.contains(point), event.scrollingDeltaY != 0 else { return false }
                if event.momentumPhase.isEmpty {
                    let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.1 : 0.9
                    let amount = event.hasPreciseScrollingDeltas ? min(1, abs(event.scrollingDeltaY) / 10) : 1
                    input.onWheel(pow(factor, amount), point)
                }
                return true
            }
            guard event.buttonNumber == 2 else { return false }
            switch event.type {
            case .otherMouseDown where visibleRect.contains(point):
                panPoint = point
                input.beginPan()
                return true
            case .otherMouseDragged:
                guard let previous = panPoint else { return false }
                panPoint = point
                input.onPan(CGSize(width: point.x - previous.x, height: point.y - previous.y))
                return true
            case .otherMouseUp:
                let wasPanning = panPoint != nil
                panPoint = nil
                return wasPanning
            default:
                return false
            }
        }
    }
}
