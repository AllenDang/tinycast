import SwiftUI

@main
struct TinycastApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true

    // Channel-aware: "Tinycast", "Tinycast Dev", or "Tinycast Beta".
    private let appName = Bundle.main.appDisplayName

    var body: some Scene {
        MenuBarExtra(
            appName, systemImage: "macwindow.on.rectangle", isInserted: $showInMenuBar
        ) {
            Button("Open \(appName)") {
                AppCore.shared.paletteCoordinator.showPalette(mode: .launcher)
            }
            Button("Clipboard History") {
                AppCore.shared.paletteCoordinator.showPalette(mode: .clipboard)
            }
            Divider()
            if !AppCore.shared.dynamicToolCoordinator.sessions.isEmpty {
                Menu("Tool Sessions") {
                    let tools = AppCore.shared.dynamicToolCoordinator
                    ForEach(tools.sessions) { session in
                        Menu(session.tool.manifest.name) {
                            Button("Show Window") { tools.show(session) }
                            Button(session.isConnected ? "End Session" : "Remove Session", role: .destructive) {
                                Task { await tools.end(session) }
                            }
                        }
                    }
                }
            }
            Button("Settings...") { AppCore.shared.paletteCoordinator.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button("Quit \(appName)") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
