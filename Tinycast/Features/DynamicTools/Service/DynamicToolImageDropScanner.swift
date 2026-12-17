import Foundation
import UniformTypeIdentifiers

enum DynamicToolImageDropScanner {
    struct File: Sendable {
        let path: String
        let identity: DynamicToolMaskFiles.FileIdentity
    }

    static func files(from urls: [URL]) throws -> [File] {
        guard (1...DynamicToolFileSelection.maximumCount).contains(urls.count) else {
            throw DynamicToolError.invalid("Drop between one and eight image files.")
        }
        var files: [File] = []
        var seen: Set<String> = []
        for url in urls {
            guard url.isFileURL, [nil, "", "localhost"].contains(url.host()) else { throw invalidFile }
            let resolved = url.resolvingSymlinksInPath()
            let path = resolved.path
            guard DynamicToolLocalPath.isValid(path), let identity = DynamicToolMaskFiles.FileIdentity(path: path),
                let properties = try? resolved.resourceValues(forKeys: [.contentTypeKey]),
                properties.contentType?.conforms(to: .image) == true else { throw invalidFile }
            if seen.insert(path).inserted { files.append(File(path: path, identity: identity)) }
        }
        guard DynamicToolFileSelection.images.accepts(.paths(files.map(\.path))) else {
            throw DynamicToolError.invalid("The dropped image paths are too long.")
        }
        return files
    }

    private static var invalidFile: DynamicToolError { .invalid("Drop image files from Finder, not folders or web links.") }
}
