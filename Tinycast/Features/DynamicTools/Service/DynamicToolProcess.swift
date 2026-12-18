import Darwin
import Foundation
import Synchronization

@MainActor
final class DynamicToolProcess {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let writeQueue = DispatchQueue(label: "com.tinycast.dynamic-tools.stdin")
    private final class WriteBudget: Sendable {
        let count = Mutex(0)
    }

    private let writes = WriteBudget()
    private let continuation: AsyncThrowingStream<DynamicToolMessage, Error>.Continuation
    let messages: AsyncThrowingStream<DynamicToolMessage, Error>

    init(tool: DynamicTool, opening: DynamicToolOpenTrace? = nil) throws {
        let stream = AsyncThrowingStream<DynamicToolMessage, Error>.makeStream(bufferingPolicy: .bufferingOldest(128))
        messages = stream.stream
        continuation = stream.continuation
        process.executableURL = tool.executable
        process.currentDirectoryURL = tool.directory
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "LANG": "en_US.UTF-8"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw DynamicToolError.invalid("The backend input pipe could not be configured.")
        }
        try process.run()
        opening?.mark("Open.Spawned")
        let decoder = Mutex(DynamicToolLines())
        output.fileHandleForReading.readabilityHandler = { handle in
            do {
                var buffer = Data(count: 8 * 1024)
                let count = buffer.withUnsafeMutableBytes { read(handle.fileDescriptor, $0.baseAddress, $0.count) }
                if count < 0 {
                    if errno == EINTR { return }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                if count == 0 {
                    handle.readabilityHandler = nil
                    try decoder.withLock { try $0.finish() }
                    stream.continuation.finish()
                    return
                }
                buffer.count = count
                let decoded = try decoder.withLock { try $0.append(buffer) }
                for message in decoded {
                    if let opening, case .snapshot = message { opening.mark("Open.SnapshotDecoded") }
                    if case .dropped = stream.continuation.yield(message) {
                        throw DynamicToolError.invalid("The backend sent updates faster than Tinycast could read them.")
                    }
                }
            } catch {
                handle.readabilityHandler = nil
                stream.continuation.finish(throwing: error)
            }
        }
    }

    func send(_ request: DynamicToolEvent, helloTrace: DynamicToolOpenTrace? = nil) throws {
        let bytes = try request.encoded()
        let writer = input.fileHandleForWriting
        let accepted = writes.count.withLock { count in
            guard count < 8 else { return false }
            count += 1
            return true
        }
        guard accepted else { throw DynamicToolError.invalid("The backend is not reading events.") }
        writeQueue.async { [continuation, writes] in
            defer { writes.count.withLock { $0 -= 1 } }
            do {
                try writer.write(contentsOf: bytes)
                helloTrace?.mark("Open.HelloWritten")
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    func close(onTerminate: @escaping @MainActor () -> Void) {
        continuation.finish()
        let writer = input.fileHandleForWriting
        let finalEvent = try? DynamicToolEvent.close.encoded()
        writeQueue.async {
            defer { try? writer.close() }
            if let finalEvent { try? writer.write(contentsOf: finalEvent) }
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            terminate()
            onTerminate()
        }
    }

    private func detach() {
        continuation.finish()
        output.fileHandleForReading.readabilityHandler = nil
    }

    func terminate() {
        detach()
        if process.isRunning { process.terminate() }
    }
}
