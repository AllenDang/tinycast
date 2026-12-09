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

    func openAuthoringFiles() {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("DynamicToolAuthoring", isDirectory: true)
        else { return }
        NSWorkspace.shared.open(folder)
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

    func launch(id: String) {
        guard let tool = tools.first(where: { $0.id == id }) else { return }
        if let session = sessions.first(where: { $0.tool.id == id && $0.isConnected }) {
            show(session)
            return
        }
        palette.hidePalette(restoreFocus: false)
        Task {
            do {
                let scanner = scanner
                let verified = try await Task.detached { try scanner.readPackage(tool.directory) }.value
                guard verified == tool else { throw DynamicToolError.invalid("The tool changed. Reload and try again.") }
                if let session = sessions.first(where: { $0.tool.id == id && $0.isConnected }) {
                    show(session)
                    return
                }
                guard sessions.filter(\.isConnected).count < 4 else {
                    throw DynamicToolError.invalid("End a running tool session before starting another.")
                }
                if sessions.count >= 8, let oldest = sessions.last(where: { !$0.isConnected }) { discard(oldest) }
                let session = DynamicToolSession(tool: verified)
                sessions.insert(session, at: 0)
                show(session)
                session.connect()
            } catch {
                _ = await presentation.reportFailure("Could Not Run Tool", error.localizedDescription,
                    DynamicToolManifest.symbol, nil)
            }
        }
    }

    func show(_ session: DynamicToolSession) {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        if palette.isVisible { palette.hidePalette(restoreFocus: false) }
        windows.show(id: windowID(session), title: session.tool.manifest.name,
            size: Theme.Size.dynamicToolWindow, resizable: true) {
            DynamicToolView(session: session)
        }
    }

    func end(_ session: DynamicToolSession) async {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        if session.isConnected {
            guard await presentation.confirm("End “\(session.tool.manifest.name)”?",
                "The tool will close and unsaved results in this session will be lost.",
                DynamicToolManifest.symbol, "End Session", .danger, .destructive) else { return }
        }
        discard(session)
    }

    func shutdown() {
        scan?.cancel()
        sessions.forEach { $0.disconnect() }
    }

    private func discard(_ session: DynamicToolSession) {
        session.disconnect()
        windows.close(id: windowID(session))
        sessions.removeAll { $0.id == session.id }
    }

    private func windowID(_ session: DynamicToolSession) -> String { "dynamic-tool-" + session.id.uuidString }
}
