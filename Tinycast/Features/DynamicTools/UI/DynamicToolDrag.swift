import CoreTransferable
import Foundation
import UniformTypeIdentifiers

private extension UTType {
    static let tinycastComponentDrag = UTType(exportedAs: "com.tinycast.dynamic-tool-component-drag", conformingTo: .data)
}

extension DynamicToolComponentDrag: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .tinycastComponentDrag) { try JSONEncoder().encode($0) }
            .visibility(.ownProcess)
    }
}

enum DynamicToolDropItem: Transferable {
    case component(DynamicToolComponentDrag)
    case file(URL)

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .tinycastComponentDrag) { bytes in
            guard bytes.count <= 512 else { throw DynamicToolError.invalid("Invalid component drag.") }
            return Self.component(try JSONDecoder().decode(DynamicToolComponentDrag.self, from: bytes))
        }
        ProxyRepresentation(importing: { (url: URL) in Self.file(url) })
    }
}
