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
        if let path = CommandLine.arguments.dropFirst().first,
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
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

    private static func makeBitmap() -> Data {
        let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 0.24, green: 0.68, blue: 0.76, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }
}
