import AppKit
import SwiftUI

@MainActor
@Observable
final class DynamicToolCoordinator {
    private let scanner: DynamicToolScanner
    private let appIndex: AppIndex
    private let palette: PaletteCoordinator
    private let windows: AuxWindowController
    private let presentation: PresentationActions
    private var tools: [DynamicTool] = []
    private(set) var sessions: [DynamicToolSession] = []
    @ObservationIgnored private var scan: Task<Void, Never>?

    init(
        scanner: DynamicToolScanner, appIndex: AppIndex, palette: PaletteCoordinator,
        windows: AuxWindowController, presentation: PresentationActions
    ) {
        self.scanner = scanner
        self.appIndex = appIndex
        self.palette = palette
        self.windows = windows
        self.presentation = presentation
    }

    func reload() {
        scan?.cancel()
        let scanner = scanner
        scan = Task { [weak self] in
            let tools = await Task.detached { scanner.tools() }.value
            guard !Task.isCancelled, let self else { return }
            self.tools = tools
            appIndex.setDynamicTools(tools)
        }
    }

    private var authoringFolder: URL? {
        Bundle.main.url(forResource: "DynamicToolAuthoring", withExtension: nil)
    }

    func openAuthoringFiles() {
        guard let folder = authoringFolder else { return }
        NSWorkspace.shared.open(folder)
    }

    func copyAuthoringPath() -> Bool {
        guard let folder = authoringFolder else { return false }
        return Paster.copyPlainText(folder.path, skipHistory: true)
    }

    func openToolsFolder() {
        do {
            try FileManager.default.createDirectory(at: scanner.directory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(scanner.directory)
        } catch {
            Task { _ = await presentation.reportFailure("Could Not Open Tools Folder", error.localizedDescription,
                DynamicToolManifest.symbol, nil) }
        }
    }

    func launch(id: String, argument: String? = nil) {
        guard let tool = tools.first(where: { $0.id == id }) else { return }
        let opening = DynamicToolOpenTrace()
        opening?.mark("Open.Dispatch")
        if argument == nil, let session = sessions.first(where: { $0.tool.id == id && $0.isConnected }) {
            show(session)
            opening?.mark("Open.Reused")
            return
        }
        palette.hidePalette(restoreFocus: false)
        Task {
            do {
                let scanner = scanner
                let verified = try await Task.detached { try scanner.verify(tool) }.value
                opening?.mark("Open.Verified")
                if argument == nil, let session = sessions.first(where: { $0.tool.id == id && $0.isConnected }) {
                    show(session)
                    opening?.mark("Open.Reused")
                    return
                }
                guard sessions.filter(\.isConnected).count < 4 else {
                    throw DynamicToolError.invalid("End a running tool session before starting another.")
                }
                if sessions.count >= 8, let oldest = sessions.last(where: { !$0.isConnected }) {
                    windows.close(id: windowID(oldest))
                }
                let session = DynamicToolSession(tool: verified)
                sessions.insert(session, at: 0)
                show(session)
                opening?.mark("Open.WindowOrdered")
                session.connect(argument: argument, opening: opening)
            } catch {
                opening?.mark("Open.Rejected")
                _ = await presentation.reportFailure("Could Not Run Tool", error.localizedDescription,
                    DynamicToolManifest.symbol, nil)
            }
        }
    }

    func show(_ session: DynamicToolSession) {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        if palette.isVisible { palette.hidePalette(restoreFocus: false) }
        windows.show(
            id: windowID(session), title: session.tool.manifest.name,
            size: Theme.Size.dynamicToolWindow, resizable: true, restorationID: session.tool.id,
            closesOnCommandQ: true,
            onClose: { [weak self, weak session] in
                guard let session else { return }
                self?.closeSession(session)
            },
            content: { DynamicToolView(session: session) })
    }

    func end(_ session: DynamicToolSession) async {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        if session.isConnected {
            guard await presentation.confirm("End “\(session.tool.manifest.name)”?",
                "The tool will close and unsaved results in this session will be lost.",
                DynamicToolManifest.symbol, "End Session", .danger, .destructive) else { return }
        }
        windows.close(id: windowID(session))
    }

    func shutdown() {
        scan?.cancel()
        sessions.forEach { $0.disconnect() }
    }

    private func closeSession(_ session: DynamicToolSession) {
        session.close()
        sessions.removeAll { $0.id == session.id }
    }

    private func windowID(_ session: DynamicToolSession) -> String { "dynamic-tool-" + session.id.uuidString }
}
