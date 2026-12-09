import SwiftUI

enum SettingsTab: Int, CaseIterable, Identifiable {
    case general, applications, systemSettings, systemActions, commands,
        aiCommands, windowManagement, clipboard, permissions, backup, miscellaneous, about, dynamicTools
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .applications: return "Applications"
        case .systemSettings: return "System Settings"
        case .systemActions: return "System Actions"
        case .commands: return "Commands"
        case .aiCommands: return "AI Commands"
        case .windowManagement: return "Window Management"
        case .clipboard: return "Clipboard"
        case .permissions: return "Permissions"
        case .backup: return "Backup"
        case .miscellaneous: return "Miscellaneous"
        case .about: return "About"
        case .dynamicTools: return "Dynamic Tools"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .applications: return "square.grid.2x2"
        case .systemSettings: return "gearshape"
        case .systemActions: return "bolt"
        case .commands: return "terminal"
        case .aiCommands: return AICommand.sfSymbol
        case .windowManagement: return "macwindow"
        case .clipboard: return "doc.on.clipboard"
        case .permissions: return "lock.shield"
        case .backup: return "arrow.up.arrow.down.circle"
        case .miscellaneous: return "ellipsis.circle"
        case .about: return "info.circle"
        case .dynamicTools: return DynamicToolManifest.symbol
        }
    }

    /// Colored icon tile, System Settings style — a small cue that makes the sidebar scannable.
    var tint: Color {
        switch self {
        case .general: return .gray
        case .applications: return .blue
        case .systemSettings: return .indigo
        case .systemActions: return .orange
        case .commands: return .green
        case .aiCommands: return .mint
        case .windowManagement: return .blue
        case .clipboard: return .orange
        case .permissions: return .blue
        case .backup: return .teal
        case .miscellaneous: return .purple
        case .about: return .pink
        case .dynamicTools: return .mint
        }
    }
}
