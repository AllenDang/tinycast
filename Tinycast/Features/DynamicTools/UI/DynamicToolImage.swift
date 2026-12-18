import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct DynamicToolImage: View {
    private enum Focus { case primary, accessory }
    private enum ImageKey: Equatable {
        case inline(Data?)
        case file(DynamicToolImageSource, Int?)
    }

    private struct Decoded {
        let key: ImageKey
        let image: CGImage?
        let pixels: Int
    }

    struct FileInput {
        let source: DynamicToolImageSource
        let pixels: Int
        let load: (Int) async throws -> CGImage
    }

    let id: String
    let bytes: Data?
    let label: String?
    let maximumHeight: CGFloat
    var onActivate: (() -> Void)?
    var activationEnabled = true
    var drag: (() -> DynamicToolComponentDrag?)?
    var accessoryAction: DynamicToolComponent.AccessoryAction?
    var onAccessoryActivate: ((String) -> Void)?
    var file: FileInput?
    var hoverLabel: String?
    var viewport: CGSize?
    var fitsViewport = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicToolRenderProbe) private var renderProbe
    @Environment(\.dynamicToolStackScope) private var stackScope
    @State private var hovering = false
    @FocusState private var focus: Focus?
    @AccessibilityFocusState private var accessibilityFocus: Focus?
    @State private var result: Decoded?

    var body: some View {
        let key = file.map { ImageKey.file($0.source, fitsViewport ? nil : $0.pixels) } ?? .inline(bytes)
        if fitsViewport {
            imageColumn {
                GeometryReader { geometry in
                    adaptiveImage(key, viewport: geometry.size)
                }
            }
        } else {
            // The image area may have no child until decoding completes.
            imageColumn { imageArea(key, viewport: viewport) }
                .task(id: key) { await loadInitial(key, pixels: file?.pixels ?? 0) }
        }
    }

    private func imageColumn(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let label { Text(label).font(Theme.Typography.sectionHeader) }
            content()
        }
    }

    private func adaptiveImage(_ key: ImageKey, viewport: CGSize) -> some View {
        let initial = DynamicToolImageFileLoader.viewportPixelBudget(
            edge: min(viewport.width, viewport.height), scale: displayScale)
        let upgrade = upgradeBudget(key, viewport: viewport)
        return imageArea(key, viewport: viewport)
            .task(id: key) { await loadInitial(key, pixels: initial) }
            .task(id: upgrade) {
                guard let file, let upgrade else { return }
                do {
                    try await Task.sleep(for: .milliseconds(180))
                    renderProbe?.record(id, .decode)
                    let image = try await file.load(upgrade)
                    guard !Task.isCancelled else { return }
                    result = Decoded(key: key, image: image, pixels: upgrade)
                } catch {
                    guard !Task.isCancelled, let result, result.key == key else { return }
                    self.result = Decoded(key: key, image: result.image, pixels: upgrade)
                }
            }
    }

    private func upgradeBudget(_ key: ImageKey, viewport: CGSize) -> Int? {
        guard file != nil, let result, result.key == key, let image = result.image,
            max(image.width, image.height) + 1 >= result.pixels else { return nil }
        let size = fittedSize(image, in: viewport)
        let pixels = DynamicToolImageFileLoader.viewportPixelBudget(edge: max(size.width, size.height), scale: displayScale)
        return pixels > result.pixels ? pixels : nil
    }

    private func imageArea(_ key: ImageKey, viewport: CGSize?) -> some View {
        Group {
            if let result, result.key == key {
                if let decoded = result.image {
                    decoratedImage(dragSource(imageControl(bitmap(decoded, viewport: viewport)), image: decoded))
                } else {
                    imageError(viewport: viewport)
                }
            } else if viewport != nil {
                Color.clear.accessibilityHidden(true)
            }
        }
        .frame(width: viewport?.width, height: viewport?.height)
    }

    private func loadInitial(_ key: ImageKey, pixels: Int) async {
        guard result?.key != key, bytes != nil || file != nil else { return }
        if result != nil { result = nil }
        renderProbe?.record(id, .decode)
        let image: CGImage?
        if let file {
            image = try? await file.load(pixels)
        } else if let bytes {
            image = await Task.detached { Self.decode(bytes) }.value
        } else {
            return
        }
        guard !Task.isCancelled else { return }
        result = Decoded(key: key, image: image, pixels: pixels)
    }

    @ViewBuilder
    private func imageError(viewport: CGSize?) -> some View {
        let message = file == nil ? "Unsupported or invalid image" : "Unsupported or unavailable image"
        let text = Text(message).foregroundStyle(.secondary)
        if let viewport {
            ViewThatFits {
                text.fixedSize()
                SymbolImage(name: "exclamationmark.triangle", size: Theme.Size.menuIcon)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(message)
            }
            .frame(width: viewport.width, height: viewport.height)
            .clipped()
            .help(message)
        } else {
            text
        }
    }

    @ViewBuilder
    private func bitmap(_ image: CGImage, viewport: CGSize?) -> some View {
        if let viewport {
            let size = fittedSize(image, in: viewport)
            raster(image).frame(width: size.width, height: size.height)
        } else {
            raster(image).scaledToFit().frame(maxHeight: maximumHeight)
        }
    }

    private func raster(_ image: CGImage) -> Image {
        Image(image, scale: 1, label: Text(label ?? "Tool image")).resizable()
    }

    private func fittedSize(_ image: CGImage, in bounds: CGSize) -> CGSize {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let factor = min(bounds.width / width, bounds.height / height)
        return CGSize(width: width * factor, height: height * factor)
    }

    @ViewBuilder
    private func decoratedImage(_ control: some View) -> some View {
        if accessoryAction != nil || hoverLabel != nil {
            let stackFocused = stackScope?.accessibilityID.map { $0 == id || $0 == accessoryAction?.id } == true
            let revealed = hovering || focus != nil || accessibilityFocus != nil || stackFocused
            control.overlay {
                if let hoverLabel, revealed || stackScope?.revealed == true {
                    DynamicToolImageHoverCaption(title: hoverLabel)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let accessoryAction, let onAccessoryActivate {
                    trackedAccessibilityFocus(.accessory, id: accessoryAction.id) {
                        DynamicToolImageAccessory(action: accessoryAction, revealed: revealed) {
                            onAccessoryActivate(accessoryAction.id)
                        }
                        .focused($focus, equals: .accessory)
                        .disabled(!activationEnabled)
                    }
                    .padding(Theme.Spacing.xxs)
                }
            }
            .onHover { value in
                if accessoryAction != nil || stackScope == nil, hovering != value { hovering = value }
            }
        } else {
            control
        }
    }

    @ViewBuilder
    private func imageControl(_ bitmap: some View) -> some View {
        trackedAccessibilityFocus(.primary, id: id) {
            if let onActivate {
                Button(action: onActivate) { bitmap }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label ?? "Open image")
                    .accessibilityIdentifier("tool-action-" + id)
                    .focused($focus, equals: .primary)
                    .disabled(!activationEnabled)
            } else {
                bitmap.accessibilityIdentifier("tool-image-" + id)
                    .focusable(hoverLabel != nil)
                    .focused($focus, equals: .primary)
            }
        }
        .accessibilityHint(hoverLabel ?? "")
    }

    @ViewBuilder
    private func trackedAccessibilityFocus<Content: View>(
        _ target: Focus, id: String, @ViewBuilder content: () -> Content
    ) -> some View {
        if let stackScope {
            content().accessibilityFocused(stackScope.accessibilityFocus, equals: id)
        } else {
            content().accessibilityFocused($accessibilityFocus, equals: target)
        }
    }

    @ViewBuilder
    private func dragSource(_ control: some View, image: CGImage) -> some View {
        if let drag {
            control.draggable(drag() ?? .invalid) {
                let edge = Theme.Size.dynamicToolDragPreviewEdge
                let size = fittedSize(image, in: CGSize(
                    width: min(edge, viewport?.width ?? CGFloat(image.width)),
                    height: min(edge, viewport?.height ?? min(maximumHeight, CGFloat(image.height)))))
                raster(image).frame(width: size.width, height: size.height).accessibilityHidden(true)
            }
            .dragConfiguration(DragConfiguration(
                operationsWithinApp: .init(allowCopy: true, allowMove: false),
                operationsOutsideApp: .init(allowCopy: false, allowMove: false)))
        } else {
            control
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
            kCGImageSourceThumbnailMaxPixelSize: 1280,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }
}

struct DynamicToolImageAccessory: View {
    let action: DynamicToolComponent.AccessoryAction
    let revealed: Bool
    let activate: () -> Void

    var body: some View {
        Button(action: activate) {
            SymbolImage(name: action.symbol, size: Theme.Size.dynamicToolAccessorySymbol)
                .foregroundStyle(.white)
                .frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                .background(.black.opacity(Theme.Colors.dynamicToolAccessoryDimming), in: Circle())
                .opacity(revealed ? 1 : 0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(revealed)
        .accessibilityLabel(action.label)
        .accessibilityIdentifier("tool-action-" + action.id)
        .help(action.label)
    }
}
