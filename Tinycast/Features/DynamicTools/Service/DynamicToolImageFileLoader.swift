import Foundation
import ImageIO
import UniformTypeIdentifiers

actor DynamicToolImageFileLoader {
    static let maximumDecodedEdge = 2560
    private static let maximumSourceEdge = 8192
    private static let maximumSourcePixels = 48_000_000

    static func pixelBudget(maxWidth: Int?, imageHeight: Int) -> Int {
        guard let maxWidth else { return maximumDecodedEdge }
        return min(maximumDecodedEdge, 2 * max(maxWidth, imageHeight))
    }

    static func viewportPixelBudget(edge: CGFloat, scale: CGFloat) -> Int {
        let step = 256
        let requested = min(CGFloat(maximumDecodedEdge), max(1, edge * scale))
        return min(maximumDecodedEdge, Int(ceil(requested / CGFloat(step))) * step)
    }

    func load(
        _ source: DynamicToolImageSource, pixels: Int, files: DynamicToolMaskFiles,
        selected: DynamicToolMaskFiles.FileIdentity?
    ) throws -> CGImage {
        try Task.checkCancellation()
        let bytes = try files.readSource(source.path, selected: selected)
        try Task.checkCancellation()
        let allowedTypes = [UTType.png, .jpeg, .heic, .webP].map(\.identifier)
        guard let input = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let type = CGImageSourceGetType(input) as String?, allowedTypes.contains(type),
            CGImageSourceGetCount(input) == 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...Self.maximumSourceEdge).contains(width),
            let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...Self.maximumSourceEdge).contains(height),
            width * height <= Self.maximumSourcePixels else {
            throw DynamicToolError.invalid("Choose a single PNG, JPEG, HEIC or WebP within 8192 pixels per side and 48 megapixels.")
        }
        let edge = min(max(1, pixels), Self.maximumDecodedEdge, max(width, height))
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(input, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary), max(bitmap.width, bitmap.height) <= edge else {
            throw DynamicToolError.invalid("The image could not be decoded.")
        }
        return bitmap
    }
}
