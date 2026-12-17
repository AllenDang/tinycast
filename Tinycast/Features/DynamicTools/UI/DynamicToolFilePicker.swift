import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DynamicToolFilePicker: View {
    let id: String
    let label: String
    let selection: DynamicToolFileSelection
    let session: DynamicToolSession
    let compact: Bool
    var actionLayout: DynamicToolComponent.Layout?
    @State private var isChoosing = false
    @State private var error: String?

    private var paths: [String] {
        let value = session.render.node(id)?.value
        if let paths = value?.paths { return paths }
        if let path = value?.text, !path.isEmpty { return [path] }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if compact {
                chooseButton(title: label, accessibilityLabel: label, layout: actionLayout)
            } else {
                Text(label).font(Theme.Typography.sectionHeader)
                HStack(spacing: Theme.Spacing.sm) {
                    chooseButton(title: chooseTitle, accessibilityLabel: "Choose \(label)")
                    Text(summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(paths.joined(separator: "\n"))
                    if !paths.isEmpty {
                        Button("Clear", action: clear).disabled(isChoosing)
                            .accessibilityLabel("Clear \(label)")
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
    }

    private func chooseButton(title: String, accessibilityLabel: String, layout: DynamicToolComponent.Layout? = nil) -> some View {
        DynamicToolActionButton(title: title, layout: layout, action: choose)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityIdentifier("tool-input-" + id)
            .disabled(isChoosing)
    }

    private var chooseTitle: String {
        switch selection {
        case .image: "Choose Image…"
        case .images: "Choose Images…"
        case .folder: "Choose Folder…"
        }
    }

    private var summary: String {
        if let path = paths.first, paths.count == 1 { return URL(fileURLWithPath: path).lastPathComponent }
        return paths.isEmpty ? "Nothing selected" : "\(paths.count) images selected"
    }

    private func choose() {
        guard let revision = session.state.revision, let window = NSApp.keyWindow,
            window.attachedSheet == nil, !isChoosing else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = selection != .folder
        panel.canChooseDirectories = selection == .folder
        panel.allowsMultipleSelection = selection == .images
        if selection != .folder { panel.allowedContentTypes = [.image] }
        isChoosing = true
        panel.beginSheetModal(for: window) { response in
            isChoosing = false
            guard response == .OK else { return }
            var seen: Set<String> = []
            let paths = panel.urls.map { $0.resolvingSymlinksInPath().path }.filter { seen.insert($0).inserted }
            save(paths, revision: revision)
        }
    }

    private func clear() {
        guard let revision = session.state.revision else { return }
        save([], revision: revision)
    }

    private func save(_ paths: [String], revision: Int) {
        do {
            try session.pickFiles(paths, id: id, revision: revision)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
