import AppKit
import SwiftUI

@main
@MainActor
struct DynamicToolResizeLayoutTest {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        Task {
            do {
                try await runFixture()
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
        app.run()
    }

    private static func runFixture() async throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try fixture(in: directory)
        defer { session.disconnect() }
        let owner = makeOwner(session)
        defer { owner.close() }
        session.connect()
        let staging = try await stagingDirectory(in: directory)
        let path = staging.appendingPathComponent("landscape.png").path
        try bitmap(width: 2400, height: 1200).write(to: URL(fileURLWithPath: path))
        try snapshot(path: path).write(to: directory.appendingPathComponent("snapshot"), atomically: true, encoding: .utf8)

        try await wait { session.state.revision == 1 || session.notice != nil }
        precondition(session.presentedDialog != nil,
            "Connected: \(session.isConnected), notice: \(session.notice ?? "none"), dialog: \(String(describing: session.render.dialog))")
        try await wait {
            owner.contentView?.layoutSubtreeIfNeeded()
            return owner.modalChild is DynamicToolDialogWindow
        }
        let window = owner.modalChild as! DynamicToolDialogWindow
        precondition(window.styleMask.contains(.resizable) && window.parent === owner && !owner.canBecomeKey)
        let host = window.contentView!
        precondition(host.frame.size == CGSize(width: 520, height: 420))
        try await wait { hasBitmap(host) }
        try await verifyLandscape(window, output: output)
        try await verifyUpdates(session, owner: owner, window: window, output: output)
        try await verifyEvents(in: directory)
        try await verifyDecodeUpgrades()
        print("Static native resize: landscape/path and portrait/inline × narrow and wide; frame, fitted bounds, footer, and v3 events verified.")
    }

    private static func verifyLandscape(_ window: NSWindow, output: URL) async throws {
        let host = window.contentView!
        window.setContentSize(CGSize(width: 340, height: 535))
        try await check(host, aspect: 2, named: "landscape-narrow", output: output)
        window.setContentSize(CGSize(width: 890, height: 510))
        host.layoutSubtreeIfNeeded()
        precondition(hasBitmap(host), "Resize should keep the already-decoded bitmap before the upgrade")
        try await check(host, aspect: 2, named: "landscape-wide", output: output)
    }

    private static func verifyUpdates(
        _ session: DynamicToolSession, owner: AuxWindow, window: NSWindow, output: URL
    ) async throws {
        let userFrame = window.frame
        try receive(#"""
        {"type":"transaction","id":"ordinary","baseRevision":1,"operations":[
          {"op":"set","id":"prompt","fields":{"label":"Updated prompt"}}
        ]}
        """#, session: session)
        try receive(#"""
        {"type":"transaction","id":"new-descriptor","baseRevision":2,"presentation":{"dialog":{
          "id":"preview-dialog","title":"Updated native title","width":400,"height":300,
          "roots":["preview"],"footer":"details","resizable":true,"fillRoot":"preview"
        }}}
        """#, session: session)
        try await wait { window.title == "Updated native title" }
        precondition(owner.modalChild === window && window.frame == userFrame)
        let image = try bitmap(width: 120, height: 240).base64EncodedString()
        try receive(#"""
        {"type":"transaction","id":"portrait","baseRevision":3,"operations":[
          {"op":"set","id":"preview","fields":{"imageSource":null,"image":"\#(image)"}}
        ]}
        """#, session: session)
        let host = window.contentView!
        try await check(host, aspect: 0.5, named: "portrait-wide", output: output)
        precondition(window.frame == userFrame)
        window.setContentSize(CGSize(width: 340, height: 535))
        try await check(host, aspect: 0.5, named: "portrait-narrow", output: output)
    }

    private static func check(_ host: NSView, aspect: CGFloat, named: String, output: URL) async throws {
        try await Task.sleep(for: .milliseconds(330))
        let rendered = capture(host)
        let scale = CGFloat(rendered.pixelsWide) / host.bounds.width
        let inset = Theme.Spacing.xxl
        let area = CGRect(x: inset, y: inset, width: host.bounds.width - 2 * inset,
            height: host.bounds.height - 72 - 4 * inset - 1)
        let height = min(area.height, area.width / aspect)
        let width = height * aspect
        let row = Int(area.midY * scale)
        let column = Int(area.midX * scale)
        let xs = (0..<rendered.pixelsWide).filter { isBitmap(rendered.colorAt(x: $0, y: row)) }
        let ys = (0..<rendered.pixelsHigh).filter { isBitmap(rendered.colorAt(x: column, y: $0)) }
        guard let left = xs.first, let right = xs.last, let top = ys.first, let bottom = ys.last else {
            preconditionFailure("Missing fitted image in \(named)")
        }
        let fit = CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale,
            width: CGFloat(right + 1 - left) / scale, height: CGFloat(bottom + 1 - top) / scale)
        print("\(named): \(fit)")
        try rendered.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("resize-\(named).png"))
        precondition(abs(fit.width - width) <= 2 && abs(fit.height - height) <= 2, "Image must fill one axis without cropping")
        precondition(abs(fit.midX - area.midX) <= 2 && abs(fit.midY - area.midY) <= 2, "Image must be centered")
    }

    private static func verifyDecodeUpgrades() async throws {
        var requests: [Int] = []
        let file = DynamicToolImage.FileInput(source: .init(id: "synthetic", path: "/unused"), pixels: 256) { pixels in
            requests.append(pixels)
            try await Task.sleep(for: .milliseconds(240))
            return raster(width: pixels, height: pixels / 2)
        }
        let image = DynamicToolImage(id: "synthetic", bytes: nil, label: nil, maximumHeight: 16,
            file: file, fitsViewport: true).environment(\.displayScale, 2)
        let host = NSHostingView(rootView: image)
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 260),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        try await wait { hasBitmap(host) }
        precondition(requests == [768])
        for width in [420, 600, 780, 980, 1280] {
            window.setContentSize(CGSize(width: width, height: 750))
            precondition(hasBitmap(host))
            try await Task.sleep(for: .milliseconds(15))
        }
        try await wait { requests.count == 2 }
        precondition(requests == [768, 2560] && hasBitmap(host))
        try await Task.sleep(for: .milliseconds(300))
        window.setContentSize(CGSize(width: 300, height: 260))
        try await Task.sleep(for: .milliseconds(250))
        precondition(requests == [768, 2560] && hasBitmap(host))
        print("Decode probe at 2×: \(requests), retained the raster through resize and upgrade.")
    }

    private static func fixture(in directory: URL) throws -> DynamicToolSession {
        let executable = directory.appendingPathComponent("run")
        let script = """
        #!/bin/sh
        IFS= read -r hello || exit 1
        printf '%s\\n' "$hello" > hello
        until [ -f snapshot ]; do /bin/sleep 0.02; done
        /bin/cat snapshot
        printf '\\n'
        while IFS= read -r event; do printf '%s\\n' "$event" >> events; done
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let manifest = DynamicToolManifest(version: 3, id: "fixture", name: "Fixture", keyword: "fixture", entry: "run")
        return DynamicToolSession(tool: .init(manifest: manifest, installation: directory, directory: directory, executable: executable))
    }

    private static func snapshot(path: String) -> String {
        #"""
        {"type":"snapshot","version":3,"presentation":{"dialog":{
          "id":"preview-dialog","title":"Resize fixture","width":520,"height":420,
          "roots":["preview"],"footer":"details","resizable":true,"fillRoot":"preview"
        }},"components":[
          {"id":"owner","type":"label","label":"Owner"},
          {"id":"preview","type":"image","imageSource":{"id":"landscape","path":"\#(path)"},
           "imageHeight":52,"layout":{"minWidth":52,"maxWidth":52,"minHeight":52}},
          {"id":"details","type":"section","children":["prompt","done"],"layout":{"height":72,"surface":"flat"}},
          {"id":"prompt","type":"label","label":"Fixture prompt"},
          {"id":"done","type":"button","label":"Done"}
        ]}
        """#.replacingOccurrences(of: "\n", with: " ")
    }

    private static func makeOwner(_ session: DynamicToolSession) -> AuxWindow {
        let owner = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 440),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: DynamicToolView(session: session))
        host.sizingOptions = []
        owner.contentView = host
        owner.isReleasedWhenClosed = false
        owner.center()
        owner.orderFrontRegardless()
        return owner
    }

    private static func receive(_ text: String, session: DynamicToolSession) throws {
        try session.receive(JSONDecoder().decode(DynamicToolMessage.self, from: Data(text.utf8)))
    }

    private static func stagingDirectory(in directory: URL) async throws -> URL {
        let hello = directory.appendingPathComponent("hello")
        try await wait { (try? Data(contentsOf: hello)).map { !$0.isEmpty } == true }
        let event = try JSONSerialization.jsonObject(with: Data(contentsOf: hello)) as! [String: Any]
        return URL(fileURLWithPath: event["imageMaskSourceDirectory"] as! String, isDirectory: true)
    }

    private static func verifyEvents(in directory: URL) async throws {
        let file = directory.appendingPathComponent("events")
        try await wait { (try? String(contentsOf: file, encoding: .utf8))?.contains("portrait") == true }
        let events = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map {
            try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any]
        }
        precondition(events.compactMap { $0["type"] as? String } == Array(repeating: "committed", count: 4))
        precondition(events.compactMap { $0["revision"] as? Int } == [1, 2, 3, 4])
        precondition(events.allSatisfy { $0["structureRevision"] as? Int == 1 })
    }

    private static func wait(line: UInt = #line, _ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        preconditionFailure("Static fixture did not settle", line: line)
    }

    private static func capture(_ view: NSView) -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let rendered = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rendered)
        return rendered
    }

    private static func hasBitmap(_ view: NSView) -> Bool {
        let rendered = capture(view)
        return isBitmap(rendered.colorAt(x: rendered.pixelsWide / 2, y: rendered.pixelsHigh / 2))
    }

    private static func isBitmap(_ color: NSColor?) -> Bool {
        guard let color = color?.usingColorSpace(.deviceRGB) else { return false }
        return color.redComponent > 0.85 && color.blueComponent > 0.85 && color.greenComponent < 0.4
    }

    private static func bitmap(width: Int, height: Int) throws -> Data {
        NSBitmapImageRep(cgImage: raster(width: width, height: height)).representation(using: .png, properties: [:])!
    }

    private static func raster(width: Int, height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
}
