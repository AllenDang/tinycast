import AppKit
import ScreenCaptureKit
import SwiftUI

private func event(_ name: String, at time: Double = Date().timeIntervalSince1970) {
    print(String(format: "%.6f\t%@", time, name))
    fflush(nil)
}

@main
@MainActor
struct DynamicToolNativeDropProbe {
    static let target = CGPoint(x: 560, y: 270)
    static let source = CGPoint(x: 200, y: 270)
    static let sample = CGRect(x: 345, y: 130, width: 450, height: 245)

    static func main() {
        let arguments = CommandLine.arguments
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        Task {
            do {
                switch arguments[1] {
                case "host": try await host(URL(fileURLWithPath: arguments[2], isDirectory: true),
                    internalDrag: arguments.contains("internal"))
                case "source": try await sourceWindow(URL(fileURLWithPath: arguments[2]))
                case "measure": try await measure(from: source, to: target, internalDrag: arguments.contains("internal"))
                case "focus": try await focus()
                default: throw ProbeError("Expected host, source, measure, or focus")
                }
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
        app.run()
    }

    private static func host(_ directory: URL, internalDrag: Bool) async throws {
        let manifest = try JSONDecoder().decode(DynamicToolManifest.self,
            from: Data(contentsOf: directory.appendingPathComponent("tool.json")))
        let session = DynamicToolSession(tool: .init(manifest: manifest, installation: directory,
            directory: directory, executable: directory.appendingPathComponent(manifest.entry)))
        let window = AuxWindow(contentRect: rectFromTop(x: 340, y: 120, width: 460, height: 500),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: DynamicToolView(session: session))
        host.sizingOptions = []
        window.title = "Dynamic Tool Native Drop Probe"
        window.contentView = host
        window.level = .floating
        window.orderFrontRegardless()
        session.connect()
        defer { session.disconnect(); window.orderOut(nil) }
        try await waitFor { session.state.revision == 1 || session.notice != nil }
        guard session.state.revision == 1 else { throw ProbeError(session.notice ?? "Disconnected") }
        let dragWindow = internalDrag ? makeInternalSource(session) : nil
        defer { dragWindow?.orderOut(nil) }
        event("host.ready")
        try await Task.sleep(for: .seconds(60))
    }

    private static func makeInternalSource(_ session: DynamicToolSession) -> NSWindow {
        let window = NSWindow(contentRect: rectFromTop(x: 120, y: 210, width: 160, height: 120),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Internal Drag Source"
        let magenta = Color(nsColor: .magenta)
        let host = NSHostingView(rootView: magenta.draggable(token(session)) {
            magenta.frame(width: 80, height: 80)
        })
        host.sizingOptions = []
        window.contentView = host
        window.level = .floating
        window.orderFrontRegardless()
        return window
    }

    private static func token(_ session: DynamicToolSession) -> DynamicToolComponentDrag {
        event("source.componentToken")
        return session.state.component(id: "source").flatMap { session.componentDrag(expected: $0) } ?? .invalid
    }

    private static func sourceWindow(_ url: URL) async throws {
        let image = NSImage(size: CGSize(width: 80, height: 80), flipped: false) { rect in
            NSColor.magenta.setFill()
            rect.fill()
            return true
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            if url.pathExtension == "jpg" {
                try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .jpeg, properties: [:])!
                    .write(to: url)
            } else {
                try Data("not an image".utf8).write(to: url)
            }
        }
        let window = NSPanel(contentRect: rectFromTop(x: 120, y: 210, width: 160, height: 120),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        let view = DragSourceView()
        view.url = url
        view.image = image
        window.title = "Drag Source"
        window.level = .statusBar
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        event("source.ready")
        try await Task.sleep(for: .seconds(60))
    }

    private static func rectFromTop(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: x, y: NSScreen.screens[0].frame.height - y - height, width: width, height: height)
    }

    private static func measure(from: CGPoint, to: CGPoint, internalDrag: Bool) async throws {
        guard CGPreflightPostEventAccess(), CGPreflightListenEventAccess(), CGPreflightScreenCaptureAccess(),
            let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                eventsOfInterest: 1 << CGEventType.leftMouseUp.rawValue, callback: { _, _, mouse, _ in
                    if mouse.getIntegerValueField(.eventSourceUserData) == 0xD09 { event("mouse.up") }
                    return Unmanaged.passUnretained(mouse)
                }, userInfo: nil) else {
            throw ProbeError("Requires Accessibility, Input Monitoring and Screen Recording permissions")
        }
        let tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        defer { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        let contents = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = contents.displays.first { $0.displayID == CGMainDisplayID() }!
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = sample
        config.width = Int(sample.width)
        config.height = Int(sample.height)
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        let pixels = PixelObserver()
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(pixels, type: .screen, sampleHandlerQueue: DispatchQueue(label: "drop-pixels"))
        try await stream.startCapture()
        try await Task.sleep(for: .milliseconds(300))
        try await drag(from: from, to: to, activateSource: internalDrag)
        try await stream.stopCapture()
    }

    private static func drag(from: CGPoint, to: CGPoint, activateSource: Bool) async throws {
        let oldPosition = CGEvent(source: nil)?.location
        defer { if let oldPosition { post(.mouseMoved, to: oldPosition) } }
        post(.mouseMoved, to: from)
        try await Task.sleep(for: .milliseconds(80))
        if activateSource {
            post(.leftMouseDown, to: from)
            post(.leftMouseUp, to: from)
            try await Task.sleep(for: .milliseconds(220))
        }
        post(.leftMouseDown, to: from)
        try await Task.sleep(for: .milliseconds(80))
        for step in 1...24 {
            let f = Double(step) / 24
            post(.leftMouseDragged, to: CGPoint(x: from.x + f * (to.x - from.x), y: from.y + f * (to.y - from.y)))
            try await Task.sleep(for: .milliseconds(16))
        }
        try await Task.sleep(for: .milliseconds(240))
        post(.leftMouseUp, to: to, tagged: true)
        try await Task.sleep(for: .seconds(2))
    }

    private static func post(_ type: CGEventType, to point: CGPoint, tagged: Bool = false) {
        let mouse = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
        mouse.setIntegerValueField(.mouseEventClickState, value: 1)
        if type == .leftMouseDragged, let current = CGEvent(source: nil)?.location {
            mouse.setIntegerValueField(.mouseEventDeltaX, value: Int64(point.x - current.x))
            mouse.setIntegerValueField(.mouseEventDeltaY, value: Int64(point.y - current.y))
        }
        if tagged { mouse.setIntegerValueField(.eventSourceUserData, value: 0xD09) }
        mouse.post(tap: .cghidEventTap)
    }

    private static func focus() async throws {
        guard CGPreflightPostEventAccess() else { throw ProbeError("Requires Accessibility permission") }
        let point = CGPoint(x: 520, y: 178)
        let oldPosition = CGEvent(source: nil)?.location
        defer { if let oldPosition { post(.mouseMoved, to: oldPosition) } }
        post(.mouseMoved, to: point)
        for _ in 0..<2 {
            post(.leftMouseDown, to: point)
            post(.leftMouseUp, to: point)
            try await Task.sleep(for: .milliseconds(180))
        }
        for pressed in [true, false] {
            let key = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: pressed)
            key?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [120])
            key?.post(tap: .cghidEventTap)
        }
        try await Task.sleep(for: .milliseconds(600))
    }

    private static func waitFor(_ predicate: () -> Bool) async throws {
        for _ in 0..<150 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw ProbeError("Host did not receive the initial snapshot")
    }
}

private struct ProbeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private final class DragSourceView: NSView, NSDraggingSource {
    var url: URL!
    var image: NSImage!
    private var began = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: CGRect) {
        NSColor.black.setFill()
        bounds.fill()
    }

    override func mouseDown(with event: NSEvent) { began = false }

    override func mouseDragged(with mouse: NSEvent) {
        guard !began else { return }
        began = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let center = convert(mouse.locationInWindow, from: nil)
        item.setDraggingFrame(CGRect(x: center.x - 40, y: center.y - 40, width: 80, height: 80), contents: image)
        beginDraggingSession(with: [item], event: mouse, source: self)
        event("source.began")
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        event("source.ended:\(operation.rawValue)")
    }
}

private final class PixelObserver: NSObject, SCStreamOutput {
    private var visible: Bool?
    private var lastVisible: Double?
    private let unixOffset = Date().timeIntervalSince1970 - CMClockGetHostTimeClock().time.seconds
    private var previewVisible = false

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let attachment = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]])?.first,
            let status = attachment[.status] as? Int, status == SCFrameStatus.complete.rawValue,
            let pixels = buffer.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return }
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        var magenta = 0
        var green = 0
        for y in stride(from: 0, to: CVPixelBufferGetHeight(pixels), by: 2) {
            for x in stride(from: 0, to: CVPixelBufferGetWidth(pixels), by: 2) {
                let pixel = bytes.advanced(by: y * rowBytes + x * 4)
                let b = Int(pixel[0]), g = Int(pixel[1]), r = Int(pixel[2])
                if r - g > 30, b - g > 30 { magenta += 1 }
                if g - r > 40, g - b > 40 { green += 1 }
            }
        }
        let time = buffer.presentationTimeStamp.seconds + unixOffset
        let found = magenta > 50
        if visible != found {
            visible = found
            if !found, let lastVisible { event("pixels.lastGhostFrame", at: lastVisible) }
            event(found ? "pixels.ghostVisible" : "pixels.ghostAbsent", at: time)
        }
        if found { lastVisible = time }
        if green > 200, !previewVisible {
            previewVisible = true
            event("pixels.previewVisible", at: time)
        }
    }
}
