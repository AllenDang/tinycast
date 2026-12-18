import AppKit
import SwiftUI
import Synchronization

@main
struct DynamicToolTransactionLayoutTest {
    typealias Counts = [String: [DynamicToolRenderProbe.Phase: Int]]

    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        let location = URL(fileURLWithPath: "/unused-static-fixture")
        let manifest = DynamicToolManifest(version: 3, id: "static", name: "Static", keyword: "static", entry: "unused")
        let session = DynamicToolSession(tool: .init(manifest: manifest, installation: location,
            directory: location, executable: location))
        let pixels = makeBitmap().base64EncodedString()
        try receive(#"""
        {"type":"snapshot","version":3,"components":[
          {"id":"composer","type":"row","children":["prompt","refs"],"layout":{"verticalAlignment":"top"}},
          {"id":"prompt","type":"multiline","label":"Prompt","editorHeight":120,"value":"An unrelated draft"},
          {"id":"refs","type":"flow","label":"Items (0)","children":["empty"],"layout":{"minWidth":180,"maxWidth":180,"height":120,"surface":"dashed","padding":"sm"}},
          {"id":"empty","type":"label","label":"No items"},
          {"id":"tasks","type":"flow","label":"Results","children":["result","card"]},
          {"id":"result","type":"image","image":"\#(pixels)","imageHeight":52,"layout":{"minWidth":52,"maxWidth":52,"minHeight":52}},
          {"id":"card","type":"stack","width":52,"height":52,"layers":[{"id":"busy"}],"layout":{"surface":"bordered"}},
          {"id":"busy","type":"progress"}
        ]}
        """#, session: session)
        let counts = Mutex<Counts>([:])
        let probe = DynamicToolRenderProbe { id, phase in counts.withLock { $0[id, default: [:]][phase, default: 0] += 1 } }
        let content = DynamicToolView(session: session).environment(\.dynamicToolRenderProbe, probe)
        let host = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 300), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        host.sizingOptions = []
        window.contentView = host
        defer { withExtendedLifetime(window) {} }
        try await settle(host)
        let before = counts.withLock { $0 }
        precondition(before["result"]?[.decode] == 1 && before["prompt"]?[.measure] != nil)
        let draft = session.render.node("prompt")!
        try receive(#"""
        {"type":"transaction","id":"static-update","baseRevision":1,"operations":[
          {"op":"remove","id":"empty"},
          {"op":"put","node":{"id":"thumb","type":"image","image":"\#(pixels)","imageHeight":52,"layout":{"minWidth":52,"maxWidth":52,"minHeight":52}}},
          {"op":"put","node":{"id":"add","type":"filePicker","label":"+","selection":"image","filePickerStyle":"compact","layout":{"minWidth":52,"maxWidth":52,"minHeight":52,"surface":"dashed"}}},
          {"op":"set","id":"refs","fields":{"label":"Items (1)","children":["thumb","add"]}}
        ]}
        """#, session: session)
        try await settle(host)
        let after = counts.withLock { $0 }
        precondition(session.render.node("prompt") === draft && draft.value == .text("An unrelated draft"))
        precondition(after["thumb"]?[.decode] == 1 && after["result"]?[.decode] == 1)
        print("Reference transaction:")
        report(before, after, ids: ["prompt", "tasks", "result", "refs", "thumb"])
        precondition(before["result"] == after["result"] && before["tasks"] == after["tasks"])
        precondition(before["prompt"]?[.body] == after["prompt"]?[.body])
        try receive(#"""
        {"type":"transaction","id":"finish-card","baseRevision":2,"operations":[
          {"op":"remove","id":"busy"},
          {"op":"set","id":"card","fields":{"layers":[{"id":"done","anchor":"fill"}]}},
          {"op":"put","node":{"id":"done","type":"image","image":"\#(pixels)","imageHeight":52,"activateOnClick":true,"draggable":true,"layout":{"minWidth":52,"maxWidth":52,"minHeight":52}}}
        ]}
        """#, session: session)
        try await settle(host)
        let finished = counts.withLock { $0 }
        precondition(finished["done"]?[.decode] == 1 && finished["result"]?[.decode] == 1)
        precondition(finished["prompt"]?[.body] == after["prompt"]?[.body])
        print("Card transaction:")
        report(after, finished, ids: ["prompt", "refs", "result", "card", "done"])
        if let path = CommandLine.arguments.dropFirst().first {
            try capture(host).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        }
        try await verifyFileCards(preview: CommandLine.arguments.dropFirst(2).first)
    }

    @MainActor
    private static func verifyFileCards(preview: String?) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("run")
        try """
        #!/bin/sh
        IFS= read -r hello || exit 1
        printf '%s\\n' "$hello" > hello.pending
        /bin/mv hello.pending hello
        /bin/cat snapshot
        IFS= read -r event || exit 1
        printf '%s\\n' "$event" >> events
        until [ -f finish ]; do /bin/sleep 0.02; done
        /bin/cat finish
        while IFS= read -r event; do printf '%s\\n' "$event" >> events; done
        """.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let ids = ["left", "right"]
        let cards = ids.map { id in
            """
            {"id":"\(id)-card","type":"stack","width":216,"height":216,"layers":[{"id":"\(id)"}],"layout":{"surface":"bordered"}},
            {"id":"\(id)","type":"progress"}
            """
        }.joined(separator: ",")
        let snapshot = """
        {"type":"snapshot","version":3,"components":[
          {"id":"results","type":"flow","children":["left-card","right-card"]}, \(cards)
        ]}
        """
        try writeLine(snapshot, to: directory.appendingPathComponent("snapshot"))

        let manifest = DynamicToolManifest(version: 3, id: "file-cards", name: "File Cards", keyword: "file-cards", entry: "run")
        let session = DynamicToolSession(tool: .init(manifest: manifest, installation: directory,
            directory: directory, executable: executable))
        let counts = Mutex<Counts>([:])
        let probe = DynamicToolRenderProbe { id, phase in counts.withLock { $0[id, default: [:]][phase, default: 0] += 1 } }
        let host = NSHostingView(rootView: DynamicToolView(session: session).environment(\.dynamicToolRenderProbe, probe))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 270), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        host.sizingOptions = []
        window.contentView = host
        defer { withExtendedLifetime(window) {} }
        session.connect()
        defer { session.disconnect() }
        let hello = directory.appendingPathComponent("hello")
        try await wait { session.state.revision == 1 && FileManager.default.fileExists(atPath: hello.path) }
        let event = try JSONSerialization.jsonObject(with: Data(contentsOf: hello)) as! [String: Any]
        let staging = URL(fileURLWithPath: event["imageMaskSourceDirectory"] as! String, isDirectory: true)
        try await settle(host)
        precondition(ids.allSatisfy { session.render.node($0)?.component?.type == .progress })
        precondition(paintedCards(capture(host)) == [false, false])

        let operations = try ids.enumerated().map { index, id in
            let url = staging.appendingPathComponent("\(id).png")
            let color = index == 0 ? CGColor(red: 1, green: 0, blue: 1, alpha: 1) : CGColor(red: 0, green: 1, blue: 1, alpha: 1)
            try makeBitmap(edge: 432, color: color).write(to: url)
            let path = String(decoding: try JSONEncoder().encode(url.path), as: UTF8.self)
            return """
            {"op":"put","node":{"id":"\(id)","type":"image","imageSource":{"id":"\(id)-png","path":\(path)},"imageHeight":216,"activateOnClick":true,"draggable":true,"layout":{"maxWidth":216}}},
            {"op":"put","node":{"id":"\(id)-badge","type":"label","label":"完成","badge":"success"}},
            {"op":"set","id":"\(id)-card","fields":{"layers":[{"id":"\(id)","anchor":"fill"},{"id":"\(id)-badge","anchor":"topLeading"}]}}
            """
        }.joined(separator: ",")
        let finish = """
        {"type":"transaction","id":"finish-file-cards","baseRevision":1,"operations":[\(operations)]}
        """
        try writeLine(finish, to: directory.appendingPathComponent("finish"))
        try await wait { session.state.revision == 2 }
        precondition(ids.allSatisfy { session.render.node($0)?.component?.type == .image })
        let events = directory.appendingPathComponent("events")
        try await wait { (try? String(contentsOf: events, encoding: .utf8))?.contains("finish-file-cards") == true }
        let replies = try String(contentsOf: events, encoding: .utf8).split(separator: "\n").map {
            try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any]
        }
        precondition(replies.compactMap { $0["type"] as? String } == ["committed", "committed"])
        var bitmap = capture(host)
        for _ in 0..<100 {
            if paintedCards(bitmap) == [true, true] { break }
            try await Task.sleep(for: .milliseconds(20))
            bitmap = capture(host)
        }
        if let preview {
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: preview))
        }
        let decodes = counts.withLock { counts in ids.map { counts[$0]?[.decode] ?? 0 } }
        let painted = paintedCards(bitmap)
        precondition(decodes == [1, 1] && painted == [true, true],
            "Committed 216pt file cards: decode attempts \(decodes), bitmap visible \(painted)")
        print("File-card transaction committed; both staged 432px PNGs decoded once and painted.")
    }

    private static func writeLine(_ text: String, to url: URL) throws {
        let line = text.replacingOccurrences(of: "\n", with: " ") + "\n"
        try line.write(to: url, atomically: true, encoding: .utf8)
    }

    @MainActor
    private static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CocoaError(.fileReadUnknown)
    }

    @MainActor
    private static func capture(_ host: NSView) -> NSBitmapImageRep {
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private static func paintedCards(_ bitmap: NSBitmapImageRep) -> [Bool] {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        return [128, 352].enumerated().map { index, center in
            [-80, 0, 80].allSatisfy { offset in
                guard let color = bitmap.colorAt(x: Int(CGFloat(center + offset) * scale), y: bitmap.pixelsHigh / 2)?
                    .usingColorSpace(.deviceRGB) else { return false }
                return color.blueComponent > 0.85 && (index == 0
                    ? color.redComponent > 0.85 && color.greenComponent < 0.4
                    : color.greenComponent > 0.85 && color.redComponent < 0.4)
            }
        }
    }

    private static func report(_ before: Counts, _ after: Counts, ids: [String]) {
        for id in ids {
            let delta = [DynamicToolRenderProbe.Phase.body, .measure, .place, .decode].map { phase in
                "\(phase.rawValue)=\((after[id]?[phase] ?? 0) - (before[id]?[phase] ?? 0))"
            }
            print("\(id): \(delta.joined(separator: " "))")
        }
    }

    @MainActor
    private static func receive(_ text: String, session: DynamicToolSession) throws {
        try session.receive(JSONDecoder().decode(DynamicToolMessage.self, from: Data(text.utf8)))
    }

    @MainActor
    private static func settle(_ host: NSView) async throws {
        for _ in 0..<20 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func makeBitmap(edge: Int = 32,
        color: CGColor = CGColor(red: 0.24, green: 0.68, blue: 0.76, alpha: 1)) -> Data {
        let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: edge, height: edge))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }
}
