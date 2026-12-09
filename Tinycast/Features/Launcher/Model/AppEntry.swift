import AppKit

struct KindDescriptor {
    let label: String
    let sectionTitle: String
    let openVerb: String
    let canRevealInFinder: Bool
    let isSymbolIcon: Bool
}

struct AppEntry: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case application
        case systemSettings
        case command
        case customCommand
        case systemAction
        case windowCommand
        case dynamicTool

        var descriptor: KindDescriptor {
            switch self {
            case .application:
                return KindDescriptor(
                    label: "Application", sectionTitle: "Applications",
                    openVerb: "Open Application", canRevealInFinder: true, isSymbolIcon: false)
            case .systemSettings:
                return KindDescriptor(
                    label: "System Setting", sectionTitle: "System Settings",
                    openVerb: "Open System Setting", canRevealInFinder: true, isSymbolIcon: false)
            case .command:
                return KindDescriptor(
                    label: "Command", sectionTitle: "Commands", openVerb: "Run Command",
                    canRevealInFinder: false, isSymbolIcon: true)
            case .customCommand:
                return KindDescriptor(
                    label: "Custom Command", sectionTitle: "Custom Commands",
                    openVerb: "Run Custom Command", canRevealInFinder: false, isSymbolIcon: true)
            case .systemAction:
                return KindDescriptor(
                    label: "System Action", sectionTitle: "System Actions",
                    openVerb: "Run System Action", canRevealInFinder: false, isSymbolIcon: true)
            case .dynamicTool:
                return KindDescriptor(
                    label: "Tool", sectionTitle: "Dynamic Tools",
                    openVerb: "Open Tool", canRevealInFinder: false, isSymbolIcon: true)
            case .windowCommand:
                return KindDescriptor(
                    label: "Window Command", sectionTitle: "Window Management",
                    openVerb: "Move Window", canRevealInFinder: false, isSymbolIcon: true)
            }
        }
    }

    let id: String  // file path (or "command:…" id) — always unique
    let name: String  // clean display name, never includes ".app"
    let url: URL
    let bundleID: String?
    let kind: Kind
    /// Secondary names ranked below the display name.
    var alternateNames: [String] = []
    var dynamicToolKeyword: String?
    /// `CFBundleExecutable`, matched literally as a last resort. Applications only.
    var executableName: String?

    /// Stable identity for learned ranking, favorites, and other per-entry preferences.
    var preferenceKey: String { bundleID ?? id }

    var searchFields: SearchFields {
        SearchFields(
            names: [name], alternateNames: dynamicToolKeyword.map { alternateNames + [$0] } ?? alternateNames,
            bundleID: bundleID, executableName: executableName)
    }

    func toolInvocation(query: String) -> DynamicToolInvocation? {
        guard kind == .dynamicTool, let keyword = dynamicToolKeyword,
            let invocation = DynamicToolInvocation(query: query), invocation.keyword == keyword
        else { return nil }
        return invocation
    }

    var kindLabel: String { kind.descriptor.label }

    var hotKeyAction: HotKeyAction? {
        switch kind {
        case .application:
            return bundleID.map { .app(bundleID: $0) }
        case .systemSettings:
            return bundleID.map { .settingsPane(bundleID: $0) }
        case .customCommand:
            return CustomCommand.id(fromEntryID: id).map { .customCommand(id: $0) }
        case .systemAction:
            return SystemActionCatalog.action(forEntryID: id).map { .systemAction(id: $0.id) }
        case .windowCommand:
            return WindowCommandCatalog.command(forEntryID: id).map { .windowCommand(id: $0.id) }
        case .command, .dynamicTool:
            return nil
        }
    }

    var canRevealInFinder: Bool { kind.descriptor.canRevealInFinder }

    /// Synthetic entries draw an SF Symbol tile; everything else uses its file icon.
    var isSymbolIcon: Bool { kind.descriptor.isSymbolIcon }

    var symbolIconName: String {
        switch kind {
        case .customCommand: return CustomCommand.sfSymbol
        case .dynamicTool: return DynamicToolManifest.symbol
        case .command: return CommandCatalog.command(for: self)?.sfSymbol ?? "questionmark"
        case .systemAction: return SystemActionCatalog.action(forEntryID: id)?.sfSymbol ?? "questionmark"
        case .windowCommand:
            return WindowCommandCatalog.command(forEntryID: id)?.sfSymbol ?? "questionmark"
        case .application, .systemSettings: return "questionmark"
        }
    }

    var icon: NSImage {
        isSymbolIcon
            ? IconCache.symbolIcon(named: symbolIconName) : IconCache.icon(forFile: url.path)
    }
}
