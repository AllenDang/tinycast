import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct DynamicToolMaskStroke: Sendable {
    enum Mode: String, CaseIterable, Identifiable, Sendable {
        case add = "Add", subtract = "Subtract", lasso = "Lasso"
        var id: Self { self }
    }

    let mode: Mode
    let points: [CGPoint]
    let diameter: CGFloat

    func path(in size: CGSize) -> CGPath? {
        guard let first = points.first else { return nil }
        let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
        let brushWidth = diameter * size.width
        if points.count == 1, mode != .lasso {
            return CGPath(ellipseIn: CGRect(x: start.x - brushWidth / 2, y: start.y - brushWidth / 2,
                width: brushWidth, height: brushWidth), transform: nil)
        }
        let path = CGMutablePath()
        path.move(to: start)
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
        }
        if mode == .lasso {
            guard points.count >= 3 else { return nil }
            path.closeSubpath()
            return path
        }
        return path.copy(strokingWithWidth: brushWidth, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}

struct DynamicToolMaskHistory: Sendable {
    enum Edit: Sendable { case stroke(DynamicToolMaskStroke), clear, undo, redo }
    private enum Step: Sendable { case stroke(DynamicToolMaskStroke), clear }
    private var steps: [Step] = []
    private var undone: [Step] = []

    static let maximumEdits = 256
    var canUndo: Bool { !steps.isEmpty }
    var canRedo: Bool { !undone.isEmpty }
    var canAddEdit: Bool { steps.count < Self.maximumEdits }

    var strokes: [DynamicToolMaskStroke] {
        let start = steps.lastIndex { if case .clear = $0 { return true }; return false }.map { $0 + 1 } ?? 0
        return steps[start...].compactMap { if case .stroke(let stroke) = $0 { return stroke }; return nil }
    }

    mutating func apply(_ edit: Edit) -> Bool {
        switch edit {
        case .undo:
            guard let step = steps.popLast() else { return false }
            undone.append(step)
        case .redo:
            guard let step = undone.popLast() else { return false }
            steps.append(step)
        case .stroke(let stroke):
            guard canAddEdit, !stroke.points.isEmpty, stroke.mode != .lasso || stroke.points.count >= 3 else { return false }
            steps.append(.stroke(stroke))
            undone.removeAll()
        case .clear:
            if !canAddEdit { steps.removeAll() } else { steps.append(.clear) }
            undone.removeAll()
        }
        return true
    }
}

enum DynamicToolMaskImage {
    static func decode(_ bytes: Data) throws -> CGImage {
        let types = [UTType.png, .jpeg, .heic, .webP].map(\.identifier)
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let type = CGImageSourceGetType(source) as String?, types.contains(type),
            CGImageSourceGetCount(source) == 1,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...4096).contains(width),
            let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...4096).contains(height) else {
            throw DynamicToolError.invalid("Choose a single PNG, JPEG, HEIC or WebP image, up to 4096 pixels per side.")
        }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let swapsAxes = (5...8).contains(orientation)
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary), image.width == (swapsAxes ? height : width),
            image.height == (swapsAxes ? width : height) else {
            throw DynamicToolError.invalid("The image could not be decoded at its original resolution.")
        }
        return image
    }

    static func png(width: Int, height: Int, history: DynamicToolMaskHistory) throws -> Data? {
        let strokes = history.strokes
        guard !strokes.isEmpty else { return nil }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = context.data?.assumingMemoryBound(to: UInt32.self) else { throw exportFailed }
        let size = CGSize(width: width, height: height)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        for stroke in strokes {
            guard let path = stroke.path(in: size) else { continue }
            context.setBlendMode(stroke.mode == .subtract ? .copy : .clear)
            context.addPath(path)
            context.fillPath(using: stroke.mode == .lasso ? .evenOdd : .winding)
        }
        guard (0..<(width * height)).contains(where: { pixels[$0] != UInt32.max }) else { return nil }
        let data = NSMutableData()
        guard let mask = context.makeImage(), let encoder = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil) else { throw exportFailed }
        CGImageDestinationAddImage(encoder, mask, nil)
        guard CGImageDestinationFinalize(encoder) else { throw exportFailed }
        return data as Data
    }

    private static var exportFailed: DynamicToolError { .invalid("The mask could not be exported as PNG.") }
}
