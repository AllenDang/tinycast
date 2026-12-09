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

    func readPackage(_ url: URL) throws -> DynamicTool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard url.pathExtension == DynamicToolManifest.packageExtension,
            values.isDirectory == true, values.isSymbolicLink != true
        else { throw DynamicToolError.invalid("Expected a .tinycast-tool folder.") }
        let manifestURL = url.appendingPathComponent("tool.json")
        guard try Self.isRegularFile(manifestURL) else { throw DynamicToolError.invalid("Missing tool.json.") }
        let file = try FileHandle(forReadingFrom: manifestURL)
        defer { try? file.close() }
        let manifest = try DynamicToolManifest.decode(file.read(upToCount: DynamicToolManifest.maximumBytes + 1) ?? Data())
        let executable = url.appendingPathComponent(manifest.entry)
        guard try Self.isRegularFile(executable), FileManager.default.isExecutableFile(atPath: executable.path)
        else { throw DynamicToolError.invalid("The tool entry must be an executable file inside the package.") }
        return DynamicTool(manifest: manifest, directory: url, executable: executable)
    }

    private static func isRegularFile(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink != true
    }
}
