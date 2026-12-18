#if DEBUG || UI_TESTING
import os

struct DynamicToolOpenTrace: Sendable {
    private static let signposter = OSSignposter(subsystem: "com.tinycast.perf", category: "DynamicToolOpen")
    private let id: OSSignpostID

    init?() {
        guard Self.signposter.isEnabled else { return nil }
        id = Self.signposter.makeSignpostID()
    }

    func mark(_ name: StaticString) {
        Self.signposter.emitEvent(name, id: id)
    }
}
#else
enum DynamicToolOpenTrace: Sendable {
    init?() { return nil }
    func mark(_: StaticString) {}
}
#endif
