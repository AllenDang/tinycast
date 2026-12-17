import Foundation

struct DynamicToolScanner: Sendable {
    let directory: URL

    init(bundleID: String) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(directory: support.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("Tools", isDirectory: true))
    }

    init(directory: URL) { self.directory = directory }

    func tools() -> [DynamicTool] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles])) ?? []
        var ids: Set<String> = []
        var keywords: Set<String> = []
        return files.filter { $0.pathExtension == DynamicToolManifest.packageExtension }
            .sorted { $0.path < $1.path }.prefix(256).compactMap { url in
                guard let tool = try? readPackage(url), !ids.contains(tool.id),
                    keywords.insert(tool.manifest.keyword.lowercased()).inserted else { return nil }
                ids.insert(tool.id)
                return tool
            }
    }

    func verify(_ tool: DynamicTool) throws -> DynamicTool {
        guard let current = try? readPackage(tool.installation), current == tool else {
            throw DynamicToolError.invalid("The tool changed. Reload and try again.")
        }
        return current
    }

    func readPackage(_ url: URL) throws -> DynamicTool {
        let toolsRoot = directory.resolvingSymlinksInPath()
        guard url.isFileURL, url.pathExtension == DynamicToolManifest.packageExtension,
            url.deletingLastPathComponent().resolvingSymlinksInPath().path == toolsRoot.path else {
            throw DynamicToolError.invalid("Expected a .tinycast-tool package in the Tools folder.")
        }
        let installation = toolsRoot.appendingPathComponent(url.lastPathComponent)
        let package = installation.resolvingSymlinksInPath()
        guard package.pathExtension == DynamicToolManifest.packageExtension, Self.hasType(S_IFDIR, at: package) else {
            throw DynamicToolError.invalid("Expected a .tinycast-tool directory or a link to one.")
        }
        let manifestURL = package.appendingPathComponent("tool.json")
        guard Self.hasType(S_IFREG, at: manifestURL) else { throw DynamicToolError.invalid("Missing regular tool.json.") }
        let file = try FileHandle(forReadingFrom: manifestURL)
        defer { try? file.close() }
        let manifest = try DynamicToolManifest.decode(file.read(upToCount: DynamicToolManifest.maximumBytes + 1) ?? Data())
        let executable = package.appendingPathComponent(manifest.entry)
        guard Self.hasType(S_IFREG, at: executable), FileManager.default.isExecutableFile(atPath: executable.path)
        else { throw DynamicToolError.invalid("The tool entry must be an executable file inside the package.") }
        return DynamicTool(manifest: manifest, installation: installation, directory: package, executable: executable)
    }

    private static func hasType(_ type: mode_t, at url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == type
    }
}
