import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@main
struct DynamicToolImageLayoutTest {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        let portrait = image(width: 80, height: 240)
        let landscape = image(width: 240, height: 80)
        let standard = try await measure(portrait, maximumHeight: Theme.Size.dynamicToolImageHeight)
        precondition(standard.height > 56 && standard.height <= 320)
        for bytes in [portrait, landscape] {
            for clickable in [false, true] {
                for draggable in [false, true] {
                    let compact = try await measure(bytes, maximumHeight: 56, clickable: clickable, draggable: draggable)
                    precondition(compact.width > 0 && compact.width <= 72)
                    precondition(compact.height > 0 && compact.height <= 56)
                    let withAccessory = try await measure(bytes, maximumHeight: 56, clickable: clickable,
                        draggable: draggable, accessory: true)
                    precondition(withAccessory == compact)
                }
            }
        }
        print("Dynamic Tool composer thumbnail layout passed.")
    }

    @MainActor
    private static func measure(_ bytes: Data, maximumHeight: CGFloat, clickable: Bool = false,
        draggable: Bool = false, accessory: Bool = false) async throws -> CGSize {
        let onActivate: (() -> Void)? = clickable ? {} : nil
        let drag = draggable ? DynamicToolComponentDrag(sessionID: UUID(), source: "ref", revision: 1, structureRevision: 1) : nil
        let action = accessory ? DynamicToolComponent.AccessoryAction(id: "details", label: "Details", symbol: "ellipsis") : nil
        let row = HStack {
            DynamicToolImage(id: "ref", bytes: bytes, label: nil, maximumHeight: maximumHeight,
                onActivate: onActivate, drag: drag.map { payload in { payload } }, accessoryAction: action, onAccessoryActivate: { _ in })
                .frame(maxWidth: 72)
        }
        let host = NSHostingView(rootView: row)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 72, height: 320), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.contentView = host
        defer { withExtendedLifetime(window) {} }
        for _ in 0..<100 {
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            if size.height > 0 { return size }
            try await Task.sleep(for: .milliseconds(10))
        }
        fatalError("The hosted thumbnail did not lay out.")
    }

    private static func image(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = NSMutableData()
        let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(encoder))
        return bytes as Data
    }
}
