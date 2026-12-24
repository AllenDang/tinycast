import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct DynamicToolsTest {
    @MainActor
    static func main() throws {
        try wire()
        try transactions()
        try initialFocus()
        try multilineSubmission()
        try longMultilineDrafts()
        try resizableDialog()
        try boundsAndPermissions()
        try checkLayout()
        try checkInputHeadings()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try checkMaskPixelsAndFiles(root)
        print("v3 protocol, atomic graph, draft, drag-token, component, and mask state checks passed (no backend).")
    }

    static func decode(_ json: String) throws -> DynamicToolMessage {
        try JSONDecoder().decode(DynamicToolMessage.self, from: Data(json.utf8))
    }

    static func txn(_ base: Int, _ operations: String, presentation: String? = nil) throws -> DynamicToolMessage {
        let extra = presentation.map { ",\"presentation\":\($0)" } ?? ""
        return try decode(#"{"type":"transaction","id":"tx","baseRevision":\#(base),"operations":[\#(operations)]\#(extra)}"#)
    }

    static func wire() throws {
        for old in [#"{"type":"view","version":2,"components":[]}"#, #"{"type":"update","revision":1}"#,
                    #"{"type":"batch","revision":1,"updates":[]}"#, #"{"type":"snapshot","version":2,"components":[]}"#] {
            precondition((try? decode(old)) == nil)
        }
        let oldManifest = Data(#"{"version":2,"id":"old","name":"Old","keyword":"old","entry":"run"}"#.utf8)
        precondition((try? DynamicToolManifest.decode(oldManifest)) == nil)
        let hello = try DynamicToolEvent.hello(argument: "draft").encoded()
        let object = try JSONSerialization.jsonObject(with: hello) as? [String: Any]
        precondition(object?["version"] as? Int == 3 && object?["capabilities"] == nil)
        var lines = DynamicToolLines()
        let chunk = try lines.append(Data(#"{"type":"snapshot","version":3,"components":["#.utf8))
        precondition(chunk.isEmpty)
        let finished = try lines.append(Data((#"{"id":"x","type":"spacer"}]}"# + "\n").utf8))
        precondition(finished.count == 1)
        try lines.finish()
        var oversized = DynamicToolLines()
        precondition((try? oversized.append(Data(repeating: 65, count: DynamicToolLines.maximumLine + 1))) == nil)
    }

    @MainActor
    static func transactions() throws {
        var state = DynamicToolViewState()
        let initial = try decode(#"""
        {"type":"snapshot","version":3,"presentation":{"dialog":{"id":"modal","title":"Details","width":440,"height":300,"roots":["detail"]}},"components":[
          {"id":"refs","type":"flow","label":"References (0)","children":["empty","clear"],"dropTarget":"imagesAndItems"},
          {"id":"empty","type":"label","label":"No images"},
          {"id":"clear","type":"button","label":"Clear","disabled":true},
          {"id":"prompt","type":"multiline","label":"Notes","value":"Initial"},
          {"id":"result","type":"stack","width":100,"height":100,"layers":[{"id":"pending"}]},
          {"id":"pending","type":"progress"},
          {"id":"detail","type":"label","label":"Unrelated dialog"}
        ]}
        """#)
        try state.apply(initial)
        precondition((try? state.apply(initial)) == nil)
        precondition(state.edit(.text("Draft"), id: "prompt"))
        let render = DynamicToolRenderState()
        render.publish(state)
        let prompt = render.node("prompt")!
        let dialog = render.node("detail")!
        let revision = state.revision

        try state.apply(txn(1, #"""
          {"op":"remove","id":"empty"},
          {"op":"set","id":"refs","fields":{"label":"References (1)","children":["thumb","add","clear"]}},
          {"op":"set","id":"clear","fields":{"disabled":false}},
          {"op":"put","node":{"id":"thumb","type":"image","image":"AA=="}},
          {"op":"put","node":{"id":"add","type":"filePicker","label":"+","selection":"image"}},
          {"op":"remove","id":"pending"},
          {"op":"set","id":"result","fields":{"layers":[{"id":"done","anchor":"fill"}]}},
          {"op":"put","node":{"id":"done","type":"image","image":"AA==","activateOnClick":true,"draggable":true}}
        """#))
        render.publish(state)
        precondition(state.revision == 2 && revision == 1 && state.structureRevision == 2)
        precondition(state.component(id: "refs")?.children == ["thumb", "add", "clear"])
        precondition(state.component(id: "empty") == nil && state.component(id: "pending") == nil)
        precondition(state.activationEvent(component: "done")?.structureRevision == 2)
        precondition(render.node("prompt") === prompt && prompt.value == .text("Draft") && render.node("detail") === dialog)
        precondition(state.dialogComponentIDs == ["detail"])

        let session = UUID()
        let drag = state.componentDrag(source: "done", sessionID: session)!
        precondition(state.componentDropEvent(drag, target: "refs", sessionID: session)?.dragSource == "done")
        precondition(state.componentDropEvent(drag, target: "refs", sessionID: UUID()) == nil)
        try state.apply(txn(2, #"{"op":"set","id":"refs","fields":{"label":"Updated"}}"#))
        precondition(state.revision == 3 && state.structureRevision == 2)
        precondition(state.componentDropEvent(drag, target: "refs", sessionID: session) == nil)
        precondition((try? state.apply(txn(2, #"{"op":"remove","id":"refs"}"#))) == nil)

        for invalid in [
            #"{"op":"set","id":"refs","fields":{"children":["missing"]}}"#,
            #"{"op":"set","id":"refs","fields":{"children":["done"]}}"#,
            #"{"op":"set","id":"refs","fields":{"children":["refs"]}}"#,
            #"{"op":"set","id":"refs","fields":{"children":["detail"]}}"#,
            #"{"op":"set","id":"refs","fields":{"unknown":true}}"#,
            #"{"op":"set","id":"add","fields":{"value":null}}"#,
            #"{"op":"remove","id":"thumb"}"#,
            #"{"op":"put","node":{"id":"bad","type":"unknown"}}"#
        ] {
            let transaction = try txn(3, #"{"op":"set","id":"clear","fields":{"disabled":true}},"# + invalid)
            precondition((try? state.apply(transaction)) == nil)
            precondition(state.revision == 3 && state.structureRevision == 2)
            precondition(state.component(id: "clear")?.disabled == false && state.inputs["prompt"] == .text("Draft"))
        }
        try state.apply(txn(3, #"{"op":"set","id":"prompt","fields":{"value":null}}"#))
        precondition(state.inputs["prompt"] == .text(""))
        try state.apply(txn(4, "", presentation: "{}"))
        precondition(state.dialog == nil && state.structureRevision == 3)
    }

    static func initialFocus() throws {
        func snapshot(_ kind: String, focus: String = "draft", disabled: Bool = false,
                      dialog: String = "") throws -> DynamicToolMessage {
            try decode(#"""
                {"type":"snapshot","version":3,"presentation":{"footer":"footer","initialFocus":"\#(focus)"\#(dialog)},
                 "components":[{"id":"footer","type":"section","children":["draft"]},
                    {"id":"draft","type":"\#(kind)","label":"Draft","disabled":\#(disabled)},
                    {"id":"details","type":"label","label":"Details"}]}
                """#)
        }
        for kind in ["text", "multiline", "search", "password"] {
            var state = DynamicToolViewState()
            try state.apply(snapshot(kind))
            precondition(!state.takeInitialFocus(for: "details"))
            try state.apply(txn(1, #"{"op":"set","id":"details","fields":{"label":"Updated"}}"#))
            precondition(state.takeInitialFocus(for: "draft"))
            precondition(!state.takeInitialFocus(for: "draft"))
            precondition((try? state.apply(txn(2, "", presentation: #"{"initialFocus":"draft"}"#))) == nil)
            precondition(state.revision == 2 && !state.takeInitialFocus(for: "draft"))
        }
        let modal = #","dialog":{"id":"modal","title":"Details","width":440,"height":300,"roots":["details"]}"#
        var state = DynamicToolViewState()
        for invalid in [try snapshot("button"), try snapshot("text", focus: "missing"),
                        try snapshot("text", disabled: true), try snapshot("text", dialog: modal)] {
            precondition((try? state.apply(invalid)) == nil && state.revision == nil)
        }
        try state.apply(snapshot("multiline"))
        try state.apply(txn(1, #"{"op":"set","id":"draft","fields":{"disabled":true}}"#))
        try state.apply(txn(2, #"{"op":"set","id":"draft","fields":{"disabled":false}}"#))
        precondition(!state.takeInitialFocus(for: "draft"))
    }

    static func multilineSubmission() throws {
        var state = DynamicToolViewState()
        try state.apply(decode(#"""
            {"type":"snapshot","version":3,"components":[
              {"id":"draft","type":"multiline","label":"Draft","submitOnEnter":true},
              {"id":"notes","type":"multiline","label":"Notes"}
            ]}
            """#))
        precondition(state.edit(.text("first\nsecond"), id: "draft"))
        let submitted = state.activationEvent(component: "draft")
        precondition(submitted?.type == .activate && submitted?.source == "draft" && submitted?.revision == 1)
        precondition(submitted?.values?["draft"] == .text("first\nsecond"))
        precondition(state.activationEvent(component: "notes") == nil)
        try state.apply(txn(1, #"{"op":"set","id":"draft","fields":{"disabled":true}}"#))
        precondition(state.activationEvent(component: "draft") == nil)
        try state.apply(txn(2, #"{"op":"set","id":"draft","fields":{"disabled":false,"submitOnEnter":false}}"#))
        precondition(state.activationEvent(component: "draft") == nil)
        try state.apply(txn(3, #"{"op":"set","id":"draft","fields":{"submitOnEnter":true}}"#))
        precondition(state.activationEvent(component: "draft")?.values?["draft"] == .text("first\nsecond"))
        let invalid = try txn(4, #"{"op":"put","node":{"id":"field","type":"text","label":"Field","submitOnEnter":true}}"#)
        precondition((try? state.apply(invalid)) == nil)
    }

    static func longMultilineDrafts() throws {
        var state = DynamicToolViewState()
        try state.apply(decode(#"""
            {"type":"snapshot","version":3,"components":[
              {"id":"draft","type":"multiline","label":"Draft","submitOnEnter":true},
              {"id":"send","type":"button","label":"Send"}
            ]}
            """#))
        precondition(state.edit(.text("previous draft"), id: "draft"))
        let pasted = String(repeating: "中文\n", count: 2000)
        precondition(state.edit(.text(pasted), id: "draft"), "Pastes above 8 KiB must replace the old draft.")
        try state.apply(txn(1, #"{"op":"set","id":"send","fields":{"label":"Submit"}}"#))
        for source in ["send", "draft"] {
            let bytes = try state.activationEvent(component: source)!.encoded()
            let event = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            let values = event?["values"] as? [String: String]
            precondition(event?["source"] as? String == source && values?["draft"] == pasted)
        }

        for oversized in [String(repeating: "x", count: DynamicToolLines.maximumLine + 1),
                          String(repeating: "\n", count: DynamicToolLines.maximumLine / 2)] {
            precondition(state.edit(.text(oversized), id: "draft"))
            let activation = state.activationEvent(component: "send")!
            precondition((try? activation.encoded()) == nil, "The whole encoded event must fit on one line.")
            precondition(state.inputs["draft"] == .text(oversized), "An unsendable draft remains editable.")
        }
        precondition(state.edit(.text("shortened"), id: "draft"))
        let shortened = state.activationEvent(component: "send")!
        precondition(shortened.values?["draft"] == .text("shortened") && (try? shortened.encoded()) != nil)
    }

    static func resizableDialog() throws {
        var state = DynamicToolViewState()
        let dialog = #"""
        "id":"preview","title":"Preview","width":640,"height":420,
        "roots":["photo","note"],"footer":"details","resizable":true
        """#
        try state.apply(decode(#"""
        {"type":"snapshot","version":3,"presentation":{"dialog":{\#(dialog),"fillRoot":"photo"}},"components":[
          {"id":"photo","type":"image","image":"AA=="},
          {"id":"note","type":"section","children":["child"]},
          {"id":"child","type":"label","label":"Nested"},
          {"id":"details","type":"button","label":"Done"},
          {"id":"owner","type":"label","label":"Owner"}
        ]}
        """#))
        precondition(state.dialog?.resizable == true && state.dialog?.fillRoot == "photo")
        for invalid in ["details", "child", "owner", "missing"] {
            let message = try txn(1, "", presentation: #"{"dialog":{\#(dialog),"fillRoot":"\#(invalid)"}}"#)
            precondition((try? state.apply(message)) == nil && state.revision == 1 && state.dialog?.fillRoot == "photo")
        }
        try state.apply(txn(1, #"{"op":"set","id":"details","fields":{"label":"Updated"}}"#,
            presentation: #"{"dialog":{\#(dialog),"fillRoot":"photo"}}"#))
        precondition(state.revision == 2 && state.structureRevision == 1)
        try state.apply(txn(2, "", presentation: #"{"dialog":{\#(dialog),"fillRoot":"note"}}"#))
        precondition(state.revision == 3 && state.structureRevision == 2 && state.dialog?.fillRoot == "note")
    }

    static func boundsAndPermissions() throws {
        var state = DynamicToolViewState()
        try state.apply(decode(#"{"type":"snapshot","version":3,"components":[{"id":"one","type":"markdown"}]}"#))
        let file = try txn(1, #"{"op":"put","node":{"id":"local","type":"image","imageSource":{"id":"original","path":"/staged/image.jpg"}}}"#)
        precondition((try? state.apply(file)) == nil && state.revision == 1)
        try state.apply(file, permitsPath: { $0 == "/staged/image.jpg" })
        let tooDeep = (1...5).map { id in
            id < 5 ? #"{"op":"put","node":{"id":"n\#(id)","type":"section","children":["n\#(id+1)"]}}"#
                : #"{"op":"put","node":{"id":"n5","type":"spacer"}}"#
        }.joined(separator: ",")
        precondition((try? state.apply(txn(2, tooDeep))) == nil)
        let tooMany = (1...95).map { #"{"op":"put","node":{"id":"n\#($0)","type":"spacer"}}"# }.joined(separator: ",")
        precondition((try? state.apply(txn(2, tooMany))) == nil)
        let markdown = String(repeating: "x", count: 60 * 1024)
        for base in 2...5 {
            try state.apply(txn(base, #"{"op":"append","id":"one","text":"\#(markdown)"}"#))
        }
        precondition((try? state.apply(txn(6, #"{"op":"append","id":"one","text":"\#(markdown)"}"#))) == nil)
        precondition(state.revision == 6 && state.component(id: "one")?.text?.utf8.count == 240 * 1024)
    }

    private static func checkLayout() throws {
        func component(_ source: String) throws -> DynamicToolComponent {
            let result = try JSONDecoder().decode(DynamicToolComponent.self, from: Data(source.utf8))
            try result.validate()
            return result
        }
        let row = try component(#"{"id":"row","type":"row","children":["gap","reply"],"layout":{"distribution":"spaceBetween","verticalAlignment":"firstTextBaseline","spacing":"sm"}}"#)
        precondition(row.layout?.distribution == .spaceBetween && row.layout?.verticalAlignment == .firstTextBaseline)
        let reply = try component(#"{"id":"reply","type":"markdown","layout":{"alignment":"trailing","textAlignment":"leading","width":"fit","maxWidth":360,"minHeight":20}}"#)
        precondition(reply.layout?.alignment == .trailing && reply.layout?.textAlignment == .leading)
        precondition(reply.layout?.width == .fit && reply.layout?.maxWidth == 360)
        let spacer = try component(#"{"id":"gap","type":"spacer","layout":{"minWidth":12}}"#)
        precondition(spacer.type == .spacer && spacer.layout?.minWidth == 12)
        for invalid in [
            #"{"id":"x","type":"markdown","layout":{"distribution":"center"}}"#,
            #"{"id":"x","type":"markdown","layout":{"minWidth":200,"maxWidth":180}}"#,
            #"{"id":"x","type":"markdown","layout":{"maxWidth":1601}}"#,
            #"{"id":"x","type":"markdown","layout":{"alignment":"up"}}"#,
            #"{"id":"x","type":"spacer","label":"Not a label"}"#,
        ] {
            precondition((try? component(invalid)) == nil)
        }
    }

    private static func checkInputHeadings() throws {
        func component(_ source: String) throws -> DynamicToolComponent {
            let component = try JSONDecoder().decode(DynamicToolComponent.self, from: Data(source.utf8))
            try component.validate()
            return component
        }

        let multiline = try component(#"{"id":"prompt","type":"multiline","label":"消息","showLabel":false}"#)
        precondition(multiline.showLabel == false && multiline.label == "消息" && multiline.isTextInput)
        let text = try component(#"{"id":"text","type":"text","label":"Title","showLabel":false}"#)
        precondition(text.showLabel == false)
        let legacy = try component(#"{"id":"prompt","type":"multiline","label":"Message"}"#)
        precondition(legacy.showLabel == nil)

        for invalid in [
            #"{"id":"x","type":"multiline","showLabel":false}"#,
            #"{"id":"x","type":"multiline","label":"Message","showLabel":"false"}"#,
            #"{"id":"x","type":"text","label":"Title","controlSize":"small"}"#,
            #"{"id":"x","type":"search","label":"Search","showLabel":false}"#,
            #"{"id":"x","type":"password","label":"Password","showLabel":false}"#,
        ] {
            precondition((try? component(invalid)) == nil)
        }
    }

    private static func checkMaskPixelsAndFiles(_ root: URL) throws {
        let fm = FileManager.default
        let source = try fixtureImage(.jpeg, width: 80, height: 48, orientation: 6)
        let oriented = try DynamicToolMaskImage.decode(source)
        precondition(oriented.width == 48 && oriented.height == 80)
        let overLimit = try fixtureImage(.png, width: 4097, height: 1)
        precondition((try? DynamicToolMaskImage.decode(overLimit)) == nil)
        precondition((try? DynamicToolMaskImage.decode(Data("not an image".utf8))) == nil)

        var history = DynamicToolMaskHistory()
        let outline = [CGPoint(x: 0.2, y: 0.1), CGPoint(x: 0.8, y: 0.1), CGPoint(x: 0.5, y: 0.5)]
        precondition(history.apply(.stroke(.init(mode: .lasso, points: outline, diameter: 0))))
        let png = try DynamicToolMaskImage.png(width: oriented.width, height: oriented.height, history: history)!
        precondition(png.count > 25 && png[24] == 8 && png[25] == 6)
        let original = try alpha(png, width: 48, height: 80)
        precondition(original[16 * 48 + 24] == 0 && original[63 * 48 + 24] == 255)
        precondition(original[0] == 255 && original[16 * 48 + 3] == 255)
        precondition(Set(original) == [0, 255])
        let brush = DynamicToolMaskStroke(mode: .subtract, points: [CGPoint(x: 0.5, y: 0.2)], diameter: 0.2)
        precondition(history.apply(.stroke(brush)))
        let erased = try alpha(DynamicToolMaskImage.png(width: 48, height: 80, history: history)!, width: 48, height: 80)
        precondition(erased[16 * 48 + 24] == 255 && erased[16 * 48 + 14] == 0)
        precondition(history.apply(.undo))
        let undo = try alpha(DynamicToolMaskImage.png(width: 48, height: 80, history: history)!, width: 48, height: 80)
        precondition(undo == original)
        precondition(history.apply(.clear))
        let empty = try DynamicToolMaskImage.png(width: 48, height: 80, history: history)
        precondition(empty == nil)
        precondition(history.apply(.undo))
        let fullErase = DynamicToolMaskStroke(mode: .subtract, points: [CGPoint(x: 0.5, y: 0.5)], diameter: 3)
        precondition(history.apply(.stroke(fullErase)))
        let fullyErased = try DynamicToolMaskImage.png(width: 48, height: 80, history: history)
        precondition(fullyErased == nil)

        let outside = root.appendingPathComponent("unapproved.jpg")
        try source.write(to: outside)
        let otherSession = try DynamicToolMaskFiles(temporaryDirectory: root)
        let staging: URL
        let exported: String
        do {
            let files = try DynamicToolMaskFiles(temporaryDirectory: root)
            staging = files.sources
            let staged = staging.appendingPathComponent("fixture.jpg")
            try source.write(to: staged)
            let stagedBytes = try files.readSource(staged.path, selected: nil)
            precondition(stagedBytes == source)
            precondition((try? otherSession.readSource(staged.path, selected: nil)) == nil)
            precondition((try? files.readSource(outside.path, selected: nil)) == nil)
            precondition((try? files.readSource(staging.path + "/../fixture.jpg", selected: nil)) == nil)
            let symlink = staging.appendingPathComponent("symlink.jpg")
            try fm.createSymbolicLink(at: symlink, withDestinationURL: outside)
            precondition((try? files.readSource(symlink.path, selected: nil)) == nil)
            let hardlink = staging.appendingPathComponent("hardlink.jpg")
            try fm.linkItem(at: outside, to: hardlink)
            precondition((try? files.readSource(hardlink.path, selected: nil)) == nil)
            let identity = DynamicToolMaskFiles.FileIdentity(path: outside.path)!
            let pickedBytes = try files.readSource(outside.path, selected: identity)
            precondition(pickedBytes == source)
            try source.write(to: outside, options: .atomic)
            precondition((try? files.readSource(outside.path, selected: identity)) == nil)
            let attributes = try fm.attributesOfItem(atPath: staging.path)
            precondition(attributes[.posixPermissions] as? Int == 0o700)
            exported = try files.publish(png)
            let next = try files.publish(png)
            precondition(exported != next && fm.fileExists(atPath: exported) && fm.fileExists(atPath: next))
        }
        precondition(!fm.fileExists(atPath: staging.path) && !fm.fileExists(atPath: exported))
    }

    private static func fixtureImage(_ type: UTType, width: Int, height: Int, orientation: Int = 1) throws -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = NSMutableData()
        let encoder = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        precondition(CGImageDestinationFinalize(encoder))
        return bytes as Data
    }

    private static func alpha(_ png: Data, width: Int, height: Int) throws -> [UInt8] {
        let image = try DynamicToolMaskImage.decode(png)
        precondition(image.width == width && image.height == height)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<(width * height)).map { bytes[$0 * 4 + 3] }
    }

}
