import Foundation

@main
struct DynamicToolsTest {
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tinycast-tools-test-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let examples = URL(fileURLWithPath: "Examples/DynamicTools", isDirectory: true)
        let scanner = DynamicToolScanner(directory: root)
        let ask = root.appendingPathComponent("Ask.tinycast-tool", isDirectory: true)
        try fm.copyItem(at: examples.appendingPathComponent(ask.lastPathComponent), to: ask)
        let escape = root.appendingPathComponent("Escape.tinycast-tool", isDirectory: true)
        try fm.copyItem(at: ask, to: escape)
        try fm.removeItem(at: escape.appendingPathComponent("ask.py"))
        try fm.createSymbolicLink(at: escape.appendingPathComponent("ask.py"), withDestinationURL: URL(fileURLWithPath: "/bin/sh"))
        precondition(scanner.tools().count == 1)
        precondition((try? scanner.readPackage(escape)) == nil)
        let duplicate = root.appendingPathComponent("Duplicate.tinycast-tool", isDirectory: true)
        try fm.copyItem(at: ask, to: duplicate)
        precondition(scanner.tools().count == 1)
        let traversal = Data(#"{"version":2,"id":"bad","name":"Bad","keyword":"bad","entry":"../bin/sh"}"#.utf8)
        precondition((try? DynamicToolManifest.decode(traversal)) == nil)
        let v1Manifest = Data(#"{"version":1,"id":"old","name":"Old","keyword":"old","entry":"old"}"#.utf8)
        precondition((try? DynamicToolManifest.decode(v1Manifest)) == nil)

        var decoder = DynamicToolLines()
        var state = DynamicToolViewState()
        let first = try decoder.append(Data(#"{"type":"view","version":2,"revision":1,"components":[{"id":"reply","type":"markdown"},"#.utf8))
        precondition(first.isEmpty)
        let next = #"{"id":"send","type":"button","label":"Send","disabled":true}]}"# + "\n"
            + #"{"type":"update","revision":1,"target":"reply","op":"append","text":"你好"}"# + "\n"
        for message in try decoder.append(Data(next.utf8)) { try state.apply(message) }
        try decoder.finish()
        precondition(state.components.first?.text == "你好")
        precondition(state.activationEvent(component: "send") == nil)
        let unknown = Data((#"{"type":"update","revision":1,"target":"missing","op":"replace","text":"x"}"# + "\n").utf8)
        let updates = try decoder.append(unknown)
        precondition(updates.count == 1 && (try? state.apply(updates[0])) == nil)
        var oversized = DynamicToolLines()
        precondition((try? oversized.append(Data(repeating: 65, count: DynamicToolLines.maximumLine + 1))) == nil)
        var partial = DynamicToolLines()
        _ = try partial.append(Data("{".utf8))
        precondition((try? partial.finish()) == nil)

        try checkLaunchInvocation()
        try checkFollowBottom()
        try checkLayout()
        try checkProgress()
        try checkInputHeadings()
        try await checkCloseEvent(root: root, scanner: scanner, template: ask)
        try checkV2State()
        try checkCollections()

        let session = DynamicToolSession(tool: try scanner.readPackage(ask))
        session.connect()
        defer { session.disconnect() }
        try await waitUntil("Python handshake", session: session) { session.state.footer == "composer" }
        session.edit(.text("Why?"), id: "question")
        session.send(component: "send")
        try await waitUntil("First stream chunk", session: session) {
            session.state.component(id: "answer")?.text?.hasSuffix("**Offline demo.** ") == true
        }
        session.send(component: "stop")
        try await waitUntil("Stop event", session: session) {
            session.state.components.first(where: { $0.id == "answer" })?.text?.contains("Stopped") == true
                && session.state.components.first(where: { $0.id == "send" })?.disabled == false
        }

        let launch = DynamicToolInvocation(query: #"  ASK　今天天气如何  "带引号" $HOME  "#)!
        let launched = DynamicToolSession(tool: try scanner.readPackage(ask))
        launched.connect(argument: launch.argument)
        defer { launched.disconnect() }
        try await waitUntil("Ask auto-starts with launch argument", session: launched) {
            guard let text = launched.state.component(id: "answer")?.text else { return false }
            return text.contains(launch.argument) && text.contains("in several updates.")
        }

        let gallery = root.appendingPathComponent("Gallery.tinycast-tool", isDirectory: true)
        try fm.copyItem(at: examples.appendingPathComponent(gallery.lastPathComponent), to: gallery)
        let browser = DynamicToolSession(tool: try scanner.readPackage(gallery))
        browser.connect()
        defer { browser.disconnect() }
        try await waitUntil("Gallery handshake", session: browser) {
            browser.state.component(id: "gallery")?.rows?.count == 3
        }
        browser.loadMore(component: "gallery")
        try await waitUntil("Gallery pagination", session: browser) {
            browser.state.component(id: "gallery")?.rows?.count == 6
                && browser.state.component(id: "gallery")?.hasMore == false
        }
        browser.edit(.text("war"), id: "query")
        browser.edit(.text("warm"), id: "query")
        try await waitUntil("Gallery search", session: browser) {
            browser.state.component(id: "all")?.rows?.map(\.id) == ["sunset", "sand", "berry"]
        }
        browser.send(component: "all", row: "berry")
        try await waitUntil("Gallery details", session: browser) {
            browser.state.component(id: "preview")?.label == "Berry preview"
                && browser.state.component(id: "details")?.metadata?.last?.value == "#9C4974"
        }

        if CommandLine.arguments.contains("--node") {
            let composer = root.appendingPathComponent("Composer.tinycast-tool", isDirectory: true)
            try fm.copyItem(at: examples.appendingPathComponent(composer.lastPathComponent), to: composer)
            let node = DynamicToolSession(tool: try scanner.readPackage(composer))
            node.connect()
            defer { node.disconnect() }
            try await waitUntil("Node handshake", session: node) { node.state.revision == 1 }
            node.edit(.text("Planner"), id: "title")
            node.edit(.number(3), id: "copies")
            node.edit(.text("numbered"), id: "format")
            node.edit(.flag(true), id: "details")
            try await waitUntil("Node layout replacement", session: node) { node.state.revision == 2 }
            precondition(node.state.inputs["title"] == .text("Planner"))
            precondition(node.state.inputs["details"] == .flag(true))
            node.send(component: "run")
            try await waitUntil("Node batch update", session: node) {
                node.state.component(id: "summary")?.text == "Built 3 numbered copies."
                    && node.state.component(id: "report")?.text?.contains("3. Planner") == true
            }
        }

        if let executable = CommandLine.arguments.dropFirst().first(where: { $0 != "--node" }) {
            let records = root.appendingPathComponent("Records.tinycast-tool", isDirectory: true)
            try fm.copyItem(at: examples.appendingPathComponent(records.lastPathComponent), to: records)
            try fm.copyItem(at: URL(fileURLWithPath: executable), to: records.appendingPathComponent("records"))
            let rust = DynamicToolSession(tool: try scanner.readPackage(records))
            rust.connect()
            defer { rust.disconnect() }
            try await waitUntil("Rust handshake", session: rust) { rust.state.components.first?.rows?.count == 2 }
            rust.send(component: "records", row: "mini")
            try await waitUntil("Rust row selection", session: rust) { rust.state.components.last?.text?.contains("Desktop") == true }
        }
        print("Dynamic tool manifest, framing, validation and backend tests passed.")
    }

    @MainActor
    private static func checkCloseEvent(root: URL, scanner: DynamicToolScanner, template: URL) async throws {
        let package = root.appendingPathComponent("Close.tinycast-tool", isDirectory: true)
        try FileManager.default.copyItem(at: template, to: package)
        let worker = package.appendingPathComponent("ask.py")
        let marker = package.appendingPathComponent("events.json")
        try """
            #!/usr/bin/env python3
            import json
            import pathlib
            import sys

            events = [json.loads(sys.stdin.readline())["type"]]
            print('{"type":"view","version":2,"revision":1,"components":[{"id":"send","type":"button","label":"Send"}]}', flush=True)
            for line in sys.stdin:
                events.append(json.loads(line)["type"])
            pathlib.Path("events.tmp").write_text(json.dumps(events))
            pathlib.Path("events.tmp").rename("events.json")
            """.write(to: worker, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: worker.path)
        let tool = try scanner.readPackage(package)
        let session = DynamicToolSession(tool: tool)
        session.connect()
        defer { session.disconnect() }
        try await waitUntil("Close fixture handshake", session: session) { session.state.revision == 1 }
        session.send(component: "send")
        session.close()
        session.close()
        precondition(!session.isConnected)
        try await waitUntil("Close and EOF", session: session) { FileManager.default.fileExists(atPath: marker.path) }
        let events = try JSONDecoder().decode([String].self, from: Data(contentsOf: marker))
        precondition(events == ["hello", "activate", "close"])
        try FileManager.default.removeItem(at: marker)

        let early = DynamicToolSession(tool: tool)
        early.connect()
        early.close()
        try await waitUntil("Close before view", session: early) { FileManager.default.fileExists(atPath: marker.path) }
        let earlyEvents = try JSONDecoder().decode([String].self, from: Data(contentsOf: marker))
        precondition(earlyEvents == ["hello", "close"])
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

    private static func checkProgress() throws {
        func message(_ source: String) throws -> DynamicToolMessage {
            try JSONDecoder().decode(DynamicToolMessage.self, from: Data(source.utf8))
        }
        func view(_ components: String) throws -> DynamicToolMessage {
            try message("""
                {"type":"view","version":2,"revision":1,"components":[\(components)]}
                """)
        }

        var state = DynamicToolViewState()
        try state.apply(view("""
            {"id":"thinking","type":"row","children":["spinner","status"],
             "layout":{"verticalAlignment":"center","distribution":"trailing","spacing":"sm"}},
            {"id":"spinner","type":"progress","label":"等待回答","controlSize":"small","showLabel":false},
            {"id":"status","type":"label","label":"AI 正在思考…"},
            {"id":"legacy","type":"progress"},
            {"id":"bar","type":"progress","progress":0,"showLabel":true}
            """))
        precondition(state.roots == ["thinking", "legacy", "bar"])
        precondition(state.component(id: "spinner")?.progress == nil)
        precondition(state.component(id: "spinner")?.controlSize == .small)
        precondition(state.component(id: "spinner")?.showLabel == false)
        precondition(state.component(id: "spinner")?.label == "等待回答")
        precondition(state.component(id: "legacy")?.controlSize == nil)
        precondition(state.component(id: "legacy")?.showLabel == nil)
        precondition(state.component(id: "bar")?.progress == 0 && state.component(id: "bar")?.showLabel == true)

        try state.apply(message(#"{"type":"update","revision":1,"target":"spinner","op":"replace","progress":0.5}"#))
        precondition(state.component(id: "spinner")?.progress == 0.5)
        precondition(state.component(id: "spinner")?.controlSize == .small)
        precondition(state.component(id: "spinner")?.showLabel == false)

        for invalid in [
            #"{"id":"x","type":"progress","controlSize":"compact"}"#,
            #"{"id":"x","type":"progress","showLabel":"false"}"#,
            #"{"id":"x","type":"label","label":"Status","controlSize":"small"}"#,
            #"{"id":"x","type":"label","label":"Status","showLabel":false}"#,
        ] {
            var fresh = DynamicToolViewState()
            precondition((try? fresh.apply(view(invalid))) == nil)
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

    private static func checkFollowBottom() throws {
        let decoder = JSONDecoder()
        let component = #"{"type":"markdown","id":"reply"}"#
        func view(_ revision: Int, flag: String) throws -> DynamicToolMessage {
            let json = #"{"type":"view","version":2,"revision":\#(revision)\#(flag),"components":[\#(component)]}"#
            return try decoder.decode(DynamicToolMessage.self, from: Data(json.utf8))
        }
        var state = DynamicToolViewState()
        try state.apply(view(1, flag: ""))
        precondition(!state.followsBottom)
        try state.apply(view(2, flag: #", "followBottom":true"#))
        precondition(state.followsBottom)
        precondition((try? view(3, flag: #", "followBottom":1"#)) == nil)
        let update = #"{"type":"update","revision":2,"target":"reply","op":"append","text":"more"}"#
        try state.apply(decoder.decode(DynamicToolMessage.self, from: Data(update.utf8)))
        precondition(state.followsBottom)
        try state.apply(view(3, flag: #", "followBottom":false"#))
        precondition(!state.followsBottom)
        let pinned = #"{"type":"view","version":2,"revision":4,"footer":"send","components":[{"id":"reply","type":"markdown"},{"id":"send","type":"button","label":"Send"}]}"#
        try state.apply(decoder.decode(DynamicToolMessage.self, from: Data(pinned.utf8)))
        precondition(state.footer == "send" && state.roots == ["reply"])
        let invalid = #"{"type":"view","version":2,"revision":5,"footer":"send","components":[{"id":"group","type":"section","children":["send"]},{"id":"send","type":"button","label":"Send"}]}"#
        let message = try decoder.decode(DynamicToolMessage.self, from: Data(invalid.utf8))
        precondition((try? state.apply(message)) == nil && state.footer == "send" && state.revision == 4)
    }

    private static func checkLaunchInvocation() throws {
        let launch = DynamicToolInvocation(query: "\tASK　你好  世界 ")
        precondition(launch?.keyword == "ask")
        precondition(launch?.argument == "你好  世界")
        precondition(DynamicToolInvocation(query: "ask") == nil)
        precondition(DynamicToolInvocation(query: "ask  ") == nil)
        precondition(DynamicToolInvocation(query: "=ask text") == nil)

        let noArgument = try DynamicToolEvent.hello(argument: nil).encoded()
        let legacy = try JSONSerialization.jsonObject(with: noArgument) as? [String: Any]
        precondition(legacy?.count == 2 && legacy?["type"] as? String == "hello" && legacy?["version"] as? Int == 2)
        let max = String(repeating: "\u{0}", count: DynamicToolViewState.maximumInput)
        let largest = try DynamicToolEvent.hello(argument: max).encoded()
        precondition(largest.count <= DynamicToolLines.maximumLine)
        precondition((try? DynamicToolEvent.hello(argument: max + "a")) == nil)
    }

    private static func checkV2State() throws {
        func message(_ text: String) throws -> DynamicToolMessage {
            try JSONDecoder().decode(DynamicToolMessage.self, from: Data(text.utf8))
        }
        let first = try message("""
            {"type":"view","version":2,"revision":1,"components":[
              {"id":"layout","type":"section","children":["name","mode","count","switch","send"]},
              {"id":"name","type":"text","label":"Name","value":"Original"},
              {"id":"mode","type":"picker","label":"Mode","options":[{"id":"one","label":"One"},{"id":"two","label":"Two"}]},
              {"id":"count","type":"stepper","label":"Count","min":1,"max":4,"value":2},
              {"id":"switch","type":"toggle","label":"Enabled","notifyOnChange":true},
              {"id":"send","type":"button","label":"Send"},
              {"id":"answer","type":"markdown","text":"before"}
            ]}
            """)
        var state = DynamicToolViewState()
        let v1View = try message(#"{"type":"view","version":1,"revision":1,"components":[{"id":"a","type":"markdown"}]}"#)
        precondition((try? state.apply(v1View)) == nil)
        let oldUpdate = #"{"type":"update","target":"answer","op":"append","text":"Missing revision"}"#
        precondition((try? message(oldUpdate)) == nil)
        let oldInput = try message("""
            {"type":"view","version":2,"revision":1,"components":[
              {"id":"name","type":"text","label":"Name","text":"Use value instead"}
            ]}
            """)
        precondition((try? state.apply(oldInput)) == nil)
        try state.apply(first)
        precondition(state.roots == ["layout", "answer"])
        precondition(!state.edit(.number(9), id: "count") && state.inputs["count"] == .number(2))
        precondition(state.edit(.flag(true), id: "switch"))
        let change = state.changeEvent(component: "switch")
        precondition(change?.type == .change && change?.revision == 1 && change?.values?["switch"] == .flag(true))
        _ = state.edit(.text("Draft"), id: "name")
        _ = state.edit(.text("two"), id: "mode")
        let event = try JSONSerialization.jsonObject(with: state.activationEvent(component: "send")!.encoded()) as? [String: Any]
        let values = event?["values"] as? [String: Any]
        precondition(values?["count"] as? Int == 2 && values?["switch"] as? Bool == true)
        let atomic = try message("""
            {"type":"batch","revision":1,"updates":[
              {"target":"answer","op":"append","text":" should not appear"},
              {"target":"missing","op":"replace","text":"invalid"}
            ]}
            """)
        precondition((try? state.apply(atomic)) == nil)
        precondition(state.component(id: "answer")?.text == "before")
        let revised = try message("""
            {"type":"view","version":2,"revision":2,"components":[
              {"id":"name","type":"text","label":"Name"}, {"id":"answer","type":"markdown","text":"new"}
            ]}
            """)
        try state.apply(revised)
        precondition(state.inputs == ["name": .text("Draft")])
        try state.apply(message(#"{"type":"update","revision":1,"target":"answer","op":"append","text":" stale"}"#))
        precondition(state.component(id: "answer")?.text == "new")
        let cycle = try message("""
            {"type":"view","version":2,"revision":3,"components":[
              {"id":"a","type":"row","children":["b"]}, {"id":"b","type":"section","children":["a"]}
            ]}
            """)
        precondition((try? state.apply(cycle)) == nil && state.revision == 2)
        let shared = try message("""
            {"type":"view","version":2,"revision":3,"components":[
              {"id":"a","type":"row","children":["name"]}, {"id":"b","type":"section","children":["name"]},
              {"id":"name","type":"text","label":"Name"}
            ]}
            """)
        precondition((try? state.apply(shared)) == nil && state.revision == 2)
    }

    private static func checkCollections() throws {
        func message(_ text: String) throws -> DynamicToolMessage {
            try JSONDecoder().decode(DynamicToolMessage.self, from: Data(text.utf8))
        }
        var state = DynamicToolViewState()
        try state.apply(message("""
            {"type":"view","version":2,"revision":1,"components":[
              {"id":"q","type":"search","label":"Query"},
              {"id":"secret","type":"password","label":"Password"},
              {"id":"day","type":"date","label":"Day","value":"2028-02-29","notifyOnChange":true},
              {"id":"run","type":"button","label":"Run"},
              {"id":"grid","type":"grid","hasMore":true,"rows":[{"id":"first","title":"First"}]},
              {"id":"table","type":"table","tableHeaders":["Name","Price"],"rows":[{"id":"one","title":"One","cells":["10"]}]}
            ]}
            """))
        precondition(state.edit(.text("secret"), id: "secret"))
        precondition(state.activationEvent(component: "run")?.values?["secret"] == .text("secret"))
        precondition(state.changeEvent(component: "q")?.values?["secret"] == nil)
        precondition(state.activationEvent(component: "table", row: "one")?.values?["secret"] == nil)
        precondition(state.loadMoreEvent(component: "grid")?.type == .loadMore)
        precondition(state.loadMoreEvent(component: "grid")?.values?["secret"] == nil)
        precondition(!state.edit(.text("2027-02-29"), id: "day"))
        precondition(state.edit(.text("2027-03-01"), id: "day"))
        precondition(state.changeEvent(component: "day")?.values?["day"] == .text("2027-03-01"))
        let append = try message(#"{"type":"update","revision":1,"target":"grid","op":"append","rows":[{"id":"next","title":"Next"}]}"#)
        try state.apply(append)
        precondition(state.component(id: "grid")?.rows?.count == 2)
        precondition((try? state.apply(append)) == nil)
        let invalidCells = try message(#"{"type":"update","revision":1,"target":"table","op":"replace","rows":[{"id":"next","title":"Next"}]}"#)
        precondition((try? state.apply(invalidCells)) == nil)
    }

    @MainActor
    private static func waitUntil(_ label: String, session: DynamicToolSession, _ condition: () -> Bool) async throws {
        for _ in 0..<120 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw DynamicToolError.invalid("\(label): \(session.notice ?? "Expected backend state did not arrive.")")
    }
}
