import AppKit
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

private extension UTType {
    static let tinycastComponentDrag = UTType(exportedAs: "com.tinycast.dynamic-tool-component-drag", conformingTo: .data)
}

extension DynamicToolComponentDrag: Transferable {
    init?(pasteboardData: Data) {
        guard pasteboardData.count <= 512,
            let drag = try? JSONDecoder().decode(Self.self, from: pasteboardData) else { return nil }
        self = drag
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .tinycastComponentDrag) { try JSONEncoder().encode($0) }
            .visibility(.ownProcess)
    }
}

extension NSPasteboard.PasteboardType {
    static let componentDrag = Self(UTType.tinycastComponentDrag.identifier)
}

enum DynamicToolDropItem {
    case component(DynamicToolComponentDrag)
    case file(URL)
}
