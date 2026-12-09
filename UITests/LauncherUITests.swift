import XCTest

@MainActor
final class LauncherUITests: XCTestCase {
    private var app: XCUIApplication!
    private var reportURL: URL!
    private var search: XCUIElement { app.textFields["launcher.search"] }

    override func setUp() async throws {
        await MainActor.run {
            continueAfterFailure = false
            app = XCUIApplication()
            app.launchEnvironment["TINYCAST_UI_COUNT"] = name.contains("Large") ? "3000" : "300"
            reportURL = FileManager.default.temporaryDirectory.appendingPathComponent("tinycast-ui-\(UUID()).json")
            XCTAssertTrue(FileManager.default.createFile(
                atPath: reportURL.appendingPathExtension("request").path, contents: Data()))
            app.launchEnvironment["TINYCAST_UI_METRICS_PATH"] = reportURL.path
            if name.contains("DynamicTool") {
                let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                app.launchEnvironment["TINYCAST_UI_TOOLS_PATH"] = project.appendingPathComponent("Examples/DynamicTools").path
            }
            if name.contains("CompactExpansion") { app.launchEnvironment["TINYCAST_UI_MODE"] = "compact" }
            if name.contains("ClipboardOpening") { app.launchEnvironment["TINYCAST_UI_MODE"] = "clipboard" }
            app.launch()
            app.activate()
            if !name.contains("DynamicTool") {
                XCTAssertTrue(search.waitForExistence(timeout: 10))
                search.click()
            }
        }
    }

    override func tearDown() async throws {
        await MainActor.run {
            app.terminate()
            app = nil
            try? FileManager.default.removeItem(at: reportURL)
            try? FileManager.default.removeItem(at: reportURL.appendingPathExtension("request"))
            try? FileManager.default.removeItem(at: reportURL.appendingPathExtension("clipboard"))
        }
    }

    private func replaceQuery(_ query: String) {
        if (search.value as? String)?.isEmpty == false {
            app.typeKey("a", modifierFlags: .command)
        }
        app.typeText(query)
        XCTAssertEqual(search.value as? String, query)
    }

    private func assertResult(_ name: String) {
        let result = app.staticTexts[name]
        if !result.exists && !result.waitForExistence(timeout: 5) {
            XCTFail("Missing result: \(name)\n\(app.debugDescription)")
        }
    }

    func testCompactExpansionShowsListBelowSearchAfterOneCharacter() {
        XCTAssertFalse(app.staticTexts["Fixture Safari"].exists)
        app.typeText("f")
        XCTAssertEqual(search.value as? String, "f")
        let firstFixture = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "Fixture ")).firstMatch
        assertRowBelowSearch(firstFixture)
    }

    func testClipboardOpeningShowsListBelowSearchWithoutTyping() {
        XCTAssertEqual(search.value as? String, "")
        assertRowBelowSearch(app.staticTexts["Today"])
    }

    private func assertRowBelowSearch(_ row: XCUIElement) {
        if !row.waitForExistence(timeout: 5) {
            XCTFail("Missing first list row: \(app.windows.debugDescription)")
            return
        }
        let frame = row.frame
        XCTAssertFalse(frame.isEmpty)
        XCTAssertGreaterThanOrEqual(frame.minY, search.frame.maxY)
    }

    func testDynamicToolRendersBackendViewAndStreamsText() {
        let open = app.buttons["Open Ask (Offline Demo)"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.click()
        let toolWindow = app.windows["Ask (Offline Demo)"]
        let send = app.buttons["tool-action-send"]
        if !send.waitForExistence(timeout: 8) {
            let values = toolWindow.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }
            XCTFail("The tool did not render: \(values)")
            return
        }
        XCTAssertFalse(app.buttons["Run"].exists)
        XCTAssertFalse(search.exists)
        let question = toolWindow.textFields["tool-input-question"]
        XCTAssertTrue(question.exists)
        question.click()
        question.typeText("Why?")
        XCTAssertEqual(question.value as? String, "Why?")
        send.click()
        let answer = toolWindow.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "in several updates.")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertTrue(send.isEnabled)
        XCTAssertFalse(toolWindow.buttons["Close Window"].exists)
        XCTAssertFalse(toolWindow.buttons["End Session"].exists)
        toolWindow.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(toolWindow.waitForNonExistence(timeout: 5))
        XCTAssertFalse(send.exists)
        let reopen = app.windows["Settings"].buttons["Reopen Ask (Offline Demo)"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
    }

    func testDynamicToolV2RendersFormAndKeepsDraftAcrossLayoutChanges() throws {
        let nodePaths = ["/usr/bin/node", "/bin/node", "/opt/homebrew/bin/node", "/usr/local/bin/node"]
        try XCTSkipUnless(nodePaths.contains(where: FileManager.default.isExecutableFile(atPath:)),
            "The v2 protocol sample uses a locally installed Node.js.")
        let title = "Report Composer (Offline Demo)"
        let open = app.buttons["Open " + title]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.click()
        let window = app.windows[title]
        let input = window.textFields["tool-input-title"]
        XCTAssertTrue(input.waitForExistence(timeout: 8))
        input.click()
        input.typeText("Planner")
        XCTAssertEqual(input.value as? String, "Planner")
        let details = window.descendants(matching: .any)["tool-input-details"].firstMatch
        XCTAssertTrue(details.exists)
        details.click()
        XCTAssertTrue(window.staticTexts["No report built yet."].waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Planner")
        window.buttons["tool-action-run"].click()
        XCTAssertTrue(window.staticTexts["Built 1 plain copy."].waitForExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts["Planner"].exists)
    }

    func testDynamicToolGallerySearchPaginationAndNativePreview() {
        let title = "Resource Gallery (Offline Demo)"
        let open = app.buttons["Open " + title]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.click()
        let window = app.windows[title]
        let preview = window.images["tool-image-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        let more = window.buttons["tool-more-gallery"]
        XCTAssertTrue(more.exists)
        more.click()
        let berry = window.buttons["tool-row-gallery-berry"]
        XCTAssertTrue(berry.waitForExistence(timeout: 5))
        XCTAssertFalse(more.exists)
        let search = window.textFields["tool-input-query"]
        search.click()
        search.typeText("warm")
        XCTAssertTrue(window.buttons["tool-row-gallery-ocean"].waitForNonExistence(timeout: 5))
        berry.click()
        XCTAssertTrue(window.staticTexts["#9C4974"].waitForExistence(timeout: 5))
        XCTAssertTrue(preview.exists)
    }

    func testTypingBackspaceAndReplacement() {
        app.typeText("Fixture Safari")
        assertResult("Fixture Safari")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertEqual(search.value as? String, "Fixture Safar")
        assertResult("Fixture Safari")
        replaceQuery("Fixture Terminal")
        assertResult("Fixture Terminal")
        XCTAssertFalse(app.staticTexts["Fixture Safari"].exists)
        replaceQuery("zzzz-no-result")
        assertResult("No apps found")
    }

    func testChineseTextInput() {
        replaceQuery("浏览器")
        assertResult("Fixture 浏览器")
    }

    func testAccentedTextInput() {
        replaceQuery("Café")
        assertResult("Fixture Café")
    }

    func testImmediateEnterTargetsCurrentResult() {
        app.typeText("Fixture Safari\n")
        assertResult("Are you sure you want to run this command?\n\n:")
        assertResult("Fixture Safari")
        app.typeKey(.escape, modifierFlags: [])
    }

    func testCalculatorUpdatesWithoutChangingAppRows() {
        replaceQuery("=1+1")
        assertResult("2")
        app.typeKey(.delete, modifierFlags: [])
        app.typeText("2")
        assertResult("3")
        XCTAssertFalse(app.staticTexts["2"].exists)
    }

    func testTieOrdering() {
        replaceQuery("Fixture Application")
        assertResult("Fixture Application 0005")
        let labels = app.staticTexts.allElementsBoundByIndex
            .compactMap { $0.value as? String }
            .filter { $0.hasPrefix("Fixture Application ") }
        XCTAssertGreaterThanOrEqual(labels.count, 2)
        XCTAssertEqual(Array(labels.prefix(2)), ["Fixture Application 0005", "Fixture Application 0006"])
    }

    func testSelectionResetsAfterEditingQuery() {
        replaceQuery("Fixture Application")
        app.typeKey(.downArrow, modifierFlags: [])
        replaceQuery("Fixture Terminal")
        app.typeKey(.return, modifierFlags: [])
        assertResult("Are you sure you want to run this command?\n\n:")
        assertResult("Fixture Terminal")
        app.typeKey(.escape, modifierFlags: [])
    }

    func testWarmTypingPerformance() throws { try measureTyping() }

    func testLargeIndexPerformance() throws { try measureTyping() }

    private func requestMetrics(reset: Bool) throws {
        try? FileManager.default.removeItem(at: reportURL)
        let file = try FileHandle(forWritingTo: reportURL.appendingPathExtension("request"))
        try file.truncate(atOffset: 0)
        try file.write(contentsOf: Data((reset ? "reset" : "export").utf8))
        try file.close()
        let url = reportURL!
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: url.path) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    private func measureTyping() throws {
        replaceQuery("Fixture Safari")
        assertResult("Fixture Safari")
        try requestMetrics(reset: true)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app)], options: options) {
            for name in ["Fixture Terminal", "Fixture Chrome", "Fixture Safari"] {
                replaceQuery(name)
                assertResult(name)
            }
        }
        try requestMetrics(reset: false)
        let data = try Data(contentsOf: reportURL)
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let samples = try XCTUnwrap(report["layoutMilliseconds"] as? [Double]).sorted()
        XCTAssertGreaterThan(samples.count, 20)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "Launcher input-to-layout samples"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("LAYOUT samples=\(samples.count) p50=\(samples[samples.count / 2]) "
              + "p95=\(samples[Int(Double(samples.count - 1) * 0.95)]) "
              + "p99=\(samples[Int(Double(samples.count - 1) * 0.99)]) "
              + "superseded=\(report["superseded"] ?? 0)")
    }
}
