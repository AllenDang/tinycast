import AppKit
import SwiftUI

@main
struct DynamicToolComposerLayoutTest {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        try checkNesting()
        let metrics = Metrics()
        let layout = try JSONDecoder().decode(DynamicToolComponent.Layout.self, from: Data(
            #"{"spacing":"sm","padding":"sm","minWidth":180,"maxWidth":180,"height":140,"surface":"dashed"}"#.utf8))
        let row = HStack(alignment: .top, spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Notes").font(Theme.Typography.sectionHeader)
                DynamicToolTextEditor(label: "Notes", text: .constant("A draft"), height: 140)
                    .modifier(Measure(id: "editor", metrics: metrics))
            }
            .modifier(Measure(id: "left", metrics: metrics))

            DynamicToolLayoutFrame(layout: layout, alignment: .topLeading, label: "Items") {
                DynamicToolFlowLayout(spacing: Theme.Spacing.sm) {
                    ForEach(0..<5) { number in
                        RoundedRectangle(cornerRadius: Theme.Radius.thumbnail)
                            .fill(Theme.Colors.controlSurface)
                            .overlay { Text(number.formatted()) }
                            .frame(width: 52, height: 52)
                            .modifier(Measure(id: "tile-\(number)", metrics: metrics))
                    }
                }
            }
            .modifier(Measure(id: "right", metrics: metrics))
        }
        .padding(Theme.Spacing.lg)
        .frame(width: 600, height: 180, alignment: .topLeading)
        .background(.black)
        .coordinateSpace(name: "fixture")
        let host = NSHostingView(rootView: row)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 180), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { withExtendedLifetime(window) {} }
        for _ in 0..<100 {
            host.layoutSubtreeIfNeeded()
            if metrics.frames.count == 8 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let published = metrics.frames
        func frame(_ id: String) -> CGRect {
            guard let frame = published[id] else { fatalError("No frame for \(id)") }
            return frame
        }
        let editor = frame("editor")
        let right = frame("right")
        let first = frame("tile-0")
        let second = frame("tile-1")
        let third = frame("tile-2")
        let fourth = frame("tile-3")
        precondition(editor.height == 140 && right.height > 140)
        precondition(abs(frame("left").height - right.height) < 1)
        precondition(right.width == 180 && first.size == CGSize(width: 52, height: 52))
        precondition(first.minY == second.minY && second.minY == third.minY)
        precondition(second.minX > first.minX && third.minX > second.minX)
        precondition(fourth.minY > first.maxY && fourth.minX == first.minX)
        if let path = CommandLine.arguments.dropFirst().first,
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        print("Editor: \(editor.height) pt; container: \(right.width) pt wide; 3 tiles on the first row.")
    }

    private static func checkNesting() throws {
        func state(nesting: String, intermediate: String) throws -> DynamicToolViewState {
            let json = #"""
                {"type":"snapshot","version":3,"presentation":{"footer":"controls"},"components":[
                  {"id":"controls","type":"section","children":["input"]},
                  {"id":"input","type":"row","children":["note","\#(nesting)"]},
                  {"id":"note","type":"multiline","label":"Notes","editorHeight":140},
                  \#(intermediate)
                  {"id":"group","type":"flow","label":"Items","children":["tile"],"dropTarget":"images",
                   "layout":{"padding":"sm","maxWidth":180,"height":140,"surface":"dashed"}},
                  {"id":"tile","type":"button","label":"Item"}]}
                """#
            var state = DynamicToolViewState()
            try state.apply(JSONDecoder().decode(DynamicToolMessage.self, from: Data(json.utf8)))
            return state
        }
        let accepted = try state(nesting: "group", intermediate: "")
        precondition(accepted.component(id: "group")?.children == ["tile"])
        let extraSection = #"{"id":"extra","type":"section","children":["group"]},"#
        precondition((try? state(nesting: "extra", intermediate: extraSection)) == nil)
    }

    @MainActor
    final class Metrics {
        var frames: [String: CGRect] = [:]
    }

    struct Measure: ViewModifier {
        let id: String
        let metrics: Metrics

        func body(content: Content) -> some View {
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named("fixture")) } action: { frame in
                metrics.frames[id] = frame
            }
        }
    }
}
