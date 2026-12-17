import Darwin
import Foundation
import Synchronization

final class DynamicToolMaskFiles: Sendable {
    struct FileIdentity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t

        init?(_ info: stat) {
            guard info.st_mode & S_IFMT == S_IFREG else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }

        init?(path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            self.init(info)
        }
    }

    private struct Budget {
        var count = 0
        var bytes = 0
        var closed = false
    }
    private let budget = Mutex(Budget())
    private let root: URL
    let sources: URL
    private let exports: URL
    private let sourceDirectory: Int32

    static let maximumSourceBytes = 64 * 1024 * 1024

    init(temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws {
        let prefix = (Bundle.main.bundleIdentifier ?? "tinycast") + "-mask.XXXXXX"
        var template = Array(temporaryDirectory.appendingPathComponent(prefix).path.utf8CString)
        guard let path = template.withUnsafeMutableBufferPointer({ buffer in
            mkdtemp(buffer.baseAddress).map { String(cString: $0) }
        }) else { throw Self.storageUnavailable }
        root = URL(fileURLWithPath: path, isDirectory: true)
        sources = root.appendingPathComponent("sources", isDirectory: true)
        exports = root.appendingPathComponent("exports", isDirectory: true)
        do {
            for directory in [sources, exports] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700])
            }
            let descriptor = open(sources.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else { throw Self.storageUnavailable }
            sourceDirectory = descriptor
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    deinit {
        close(sourceDirectory)
        cleanUp()
    }

    func cleanUp() {
        let wasOpen = budget.withLock { usage in
            guard !usage.closed else { return false }
            usage.closed = true
            return true
        }
        if wasOpen { try? FileManager.default.removeItem(at: root) }
    }

    func permitsSource(_ path: String, selected: FileIdentity?) -> Bool {
        DynamicToolLocalPath.isValid(path) && (stagedName(path) != nil || selected != nil)
    }

    private func stagedName(_ path: String) -> String? {
        let prefix = sources.path + "/"
        guard path.hasPrefix(prefix) else { return nil }
        let name = String(path.dropFirst(prefix.count))
        return !name.isEmpty && name != "." && name != ".." && !name.contains("/") ? name : nil
    }

    func readSource(_ path: String, selected: FileIdentity?) throws -> Data {
        guard DynamicToolLocalPath.isValid(path) else { throw Self.invalidSource }
        let name = stagedName(path)
        guard name != nil || selected != nil else {
            throw DynamicToolError.invalid("Choose the source in this tool or use its image staging directory.")
        }
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        let fd = name.map { openat(sourceDirectory, $0, flags) } ?? open(path, flags)
        guard fd >= 0 else { throw Self.invalidSource }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, let identity = FileIdentity(info),
            name != nil ? info.st_nlink == 1 : selected == identity,
            (1...Int64(Self.maximumSourceBytes)).contains(info.st_size),
            let bytes = try file.read(upToCount: Self.maximumSourceBytes + 1),
            Int64(bytes.count) == info.st_size else { throw Self.invalidSource }
        return bytes
    }

    func publish(_ png: Data) throws -> String {
        let url = exports.appendingPathComponent(UUID().uuidString + ".png")
        try budget.withLock { usage in
            guard !usage.closed else { throw Self.storageUnavailable }
            guard usage.count < 512, usage.bytes + png.count <= 256 * 1024 * 1024 else {
                throw DynamicToolError.invalid("This session has reached its mask export limit. Start a new session to continue.")
            }
            try png.write(to: url, options: .withoutOverwriting)
            usage.count += 1
            usage.bytes += png.count
        }
        return url.path
    }

    private static var storageUnavailable: DynamicToolError { .invalid("Temporary mask storage is unavailable.") }
    private static var invalidSource: DynamicToolError { .invalid("The image source is unavailable or exceeds 64 MiB.") }
}
