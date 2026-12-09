import SwiftUI

struct DynamicToolsSettingsView: View {
    @Environment(DynamicToolCoordinator.self) private var coordinator

    var body: some View {
        SettingsPane(title: "Dynamic Tools", subtitle: "Local programs that provide their own Tinycast interface.") {
            SettingsCard {
                SettingsRow(title: "Tools Folder", subtitle: "Add trusted .tinycast-tool folders, then reload.",
                    systemImage: DynamicToolManifest.symbol, tint: .mint) {
                    Button("Open Folder") { coordinator.openToolsFolder() }
                }
                SettingsDivider()
                SettingsRow(title: "Reload Tools", subtitle: "Reads tool manifests without running programs.",
                    systemImage: "arrow.clockwise", tint: .mint) {
                    Button("Reload") { coordinator.reload() }
                }
                SettingsDivider()
                SettingsRow(title: "Authoring Guide", subtitle: "GBNF grammars, instructions, and an offline example.",
                    systemImage: "book", tint: .mint) {
                    Button("Show Files") { coordinator.openAuthoringFiles() }
                }
            }
            if !coordinator.sessions.isEmpty {
                SettingsCard(header: "Tool Sessions") {
                    ForEach(coordinator.sessions) { session in
                        SettingsRow(title: session.tool.manifest.name, subtitle: session.isConnected ? "Connected" : "Exited",
                            systemImage: DynamicToolManifest.symbol, tint: .mint) {
                            Button("Open") { coordinator.show(session) }
                                .accessibilityLabel("Reopen \(session.tool.manifest.name)")
                            Button(session.isConnected ? "End Session" : "Remove Session", role: .destructive) {
                                Task { await coordinator.end(session) }
                            }
                        }
                    }
                }
            }
            LauncherItemsCard(kind: .dynamicTool, header: "Tools", searchPrompt: "Search tools…") {
                coordinator.launch(id: $0.id)
            }
        }
    }
}
