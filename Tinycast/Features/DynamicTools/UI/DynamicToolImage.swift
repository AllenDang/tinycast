import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct DynamicToolImage: View {
    let id: String
    let bytes: Data?
    let label: String?
    @State private var decoded: CGImage?
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let label { Text(label).font(Theme.Typography.sectionHeader) }
            if let decoded {
                Image(decoded, scale: 1, label: Text(label ?? "Tool image"))
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: Theme.Size.dynamicToolImageHeight)
                    .accessibilityIdentifier("tool-image-" + id)
            } else if invalid {
                Text("Unsupported or invalid image").foregroundStyle(.secondary)
            }
        }
        .task(id: bytes) {
            decoded = nil
            invalid = false
            guard let bytes else { return }
            let image = await Task.detached { Self.decode(bytes) }.value
            guard !Task.isCancelled else { return }
            decoded = image
            invalid = image == nil
        }
    }

    nonisolated private static func decode(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let type = CGImageSourceGetType(source) as String?,
            type == UTType.png.identifier || type == UTType.jpeg.identifier,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...4096).contains(width),
            let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...4096).contains(height)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1280
        ] as CFDictionary)
    }
}
