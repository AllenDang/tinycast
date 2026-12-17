import AppKit
import Carbon.HIToolbox
import SwiftUI

struct DynamicToolMaskCanvas: View {
    let label: String
    @Bindable var editor: DynamicToolMaskSession
    let height: CGFloat
    let enabled: Bool
    let onEdit: (DynamicToolMaskHistory.Edit) -> Void
    @State private var viewportSize: CGSize = .zero
    @State private var magnification: CGFloat?
    @State private var offset: CGSize = .zero
    @State private var panMode = false
    @State private var primaryPanOrigin: CGSize?
    @State private var draft: Draft?
    @GestureState private var dragging = false
    @FocusState private var canvasFocused: Bool

    private struct Draft {
        let mode: DynamicToolMaskStroke.Mode
        let diameter: CGFloat
        var points: [CGPoint] = []

        var stroke: DynamicToolMaskStroke { .init(mode: mode, points: points, diameter: diameter) }

        mutating func append(_ location: CGPoint, in frame: CGRect) {
            let x = (location.x - frame.minX) / frame.width
            let y = (location.y - frame.minY) / frame.height
            let point = CGPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
            if let last = points.last,
                hypot((point.x - last.x) * frame.width, (point.y - last.y) * frame.height) < 1 { return }
            if points.count == 1024 { points = stride(from: 0, to: points.count, by: 2).map { points[$0] } }
            points.append(point)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(label).font(Theme.Typography.sectionHeader)
            if let image = editor.image {
                DynamicToolMaskToolbar(editor: editor, isPanning: panMode, zoom: zoom(image, in: viewportSize),
                    enabled: enabled, select: selectMode, togglePan: togglePan, edit: edit,
                    zoomBy: { changeZoom($0, anchor: nil) }, resetZoom: resetZoom)
                viewport(image)
                if !editor.history.canAddEdit {
                    Text("Edit limit reached. Undo or clear to continue.").foregroundStyle(.secondary)
                }
            } else if editor.isLoading {
                ProgressView("Loading source image…").controlSize(.small)
            }
            if let error = editor.error { Text(error).foregroundStyle(.secondary) }
        }
        .onChange(of: enabled) { _, active in if !active { cancelDrag() } }
        .onChange(of: dragging) { _, active in if !active { cancelDrag() } }
        .onChange(of: canvasFocused) { _, active in if !active { cancelDrag() } }
    }

    private func viewport(_ image: CGImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        return GeometryReader { geometry in
            let size = geometry.size
            let frame = imageFrame(image, in: size)
            ZStack {
                Canvas { context, _ in
                    context.draw(Image(image, scale: 1, label: Text(label)), in: frame)
                }
                Canvas { context, _ in
                    var context = context
                    context.clip(to: Path(frame))
                    context.translateBy(x: frame.minX, y: frame.minY)
                    for stroke in (editor.pendingHistory ?? editor.history).strokes {
                        draw(stroke, context: context, size: frame.size)
                    }
                    if let draft { draw(draft.stroke, context: context, size: frame.size) }
                }
                .opacity(Theme.Colors.maskSelectionOpacity)
            }
            .contentShape(Rectangle())
            .gesture(primaryDrag(frame: frame, imageWidth: image.width))
        }
        .background(Theme.Colors.cardFill, in: shape)
        .background {
            DynamicToolMaskInput(cursor: panMode ? .openHand : .crosshair, enabled: enabled,
                onWheel: { changeZoom($0, anchor: $1) }, beginPan: beginMiddlePan, onPan: pan, onKey: handleKey)
        }
        .frame(height: height)
        .clipShape(shape)
        .overlay { if canvasFocused { shape.strokeBorder(Theme.Colors.border).allowsHitTesting(false) } }
        .focusable()
        .focused($canvasFocused)
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { size in
            viewportSize = size
            cancelDrag()
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier("tool-mask-" + editor.id)
        .accessibilityHint("B selects Brush, E selects Eraser, brackets resize. Scroll to zoom or use Pan to move the canvas.")
        .accessibilityAction(named: Text("Pan left")) { pan(CGSize(width: -Theme.Size.dynamicToolMaskButton, height: 0)) }
        .accessibilityAction(named: Text("Pan right")) { pan(CGSize(width: Theme.Size.dynamicToolMaskButton, height: 0)) }
        .accessibilityAction(named: Text("Pan up")) { pan(CGSize(width: 0, height: -Theme.Size.dynamicToolMaskButton)) }
        .accessibilityAction(named: Text("Pan down")) { pan(CGSize(width: 0, height: Theme.Size.dynamicToolMaskButton)) }
    }

    private func primaryDrag(frame: CGRect, imageWidth: Int) -> some Gesture {
        DragGesture(minimumDistance: 0).updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard enabled else { return }
                if !canvasFocused { canvasFocused = true }
                if panMode {
                    if primaryPanOrigin == nil { primaryPanOrigin = offset }
                    if let origin = primaryPanOrigin {
                        offset = CGSize(width: origin.width + value.translation.width,
                            height: origin.height + value.translation.height)
                    }
                } else if editor.history.canAddEdit, frame.contains(value.startLocation) {
                    if draft == nil {
                        draft = Draft(mode: editor.mode, diameter: CGFloat(editor.brushSize) / CGFloat(imageWidth))
                        draft?.append(value.startLocation, in: frame)
                    }
                    draft?.append(value.location, in: frame)
                }
            }
            .onEnded { value in
                defer { cancelDrag() }
                guard enabled, var draft else { return }
                draft.append(value.location, in: frame)
                onEdit(.stroke(draft.stroke))
            }
    }

    private func cancelDrag() {
        draft = nil
        primaryPanOrigin = nil
    }

    private func selectMode(_ mode: DynamicToolMaskStroke.Mode) {
        cancelDrag()
        editor.mode = mode
        panMode = false
        canvasFocused = true
    }

    private func togglePan() {
        cancelDrag()
        panMode.toggle()
        canvasFocused = true
    }

    private func beginMiddlePan() {
        guard enabled else { return }
        cancelDrag()
        canvasFocused = true
    }

    private func pan(_ delta: CGSize) {
        guard enabled else { return }
        offset = CGSize(width: offset.width + delta.width, height: offset.height + delta.height)
    }

    private func edit(_ change: DynamicToolMaskHistory.Edit) {
        canvasFocused = true
        cancelDrag()
        onEdit(change)
    }

    private func zoom(_ image: CGImage, in viewport: CGSize) -> CGFloat {
        if let magnification { return magnification }
        guard viewport.width > 0, viewport.height > 0 else { return 1 }
        let inset = Theme.Spacing.xxl * 2
        return min(1, max(1, viewport.width - inset) / CGFloat(image.width),
            max(1, viewport.height - inset) / CGFloat(image.height))
    }

    private func imageFrame(_ image: CGImage, in viewport: CGSize) -> CGRect {
        let scale = zoom(image, in: viewport)
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        return CGRect(x: (viewport.width - width) / 2 + offset.width, y: (viewport.height - height) / 2 + offset.height,
            width: width, height: height)
    }

    private func changeZoom(_ factor: CGFloat, anchor: CGPoint?) {
        guard enabled, draft == nil, primaryPanOrigin == nil, let image = editor.image else { return }
        let current = zoom(image, in: viewportSize)
        let limits = DynamicToolMaskToolbar.zoomRange
        if current < limits.lowerBound, factor < 1 { return }
        let newZoom = min(limits.upperBound, max(limits.lowerBound, current * factor))
        let center = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        let point = anchor ?? center
        let ratio = newZoom / current
        let (dx, dy) = (point.x - center.x, point.y - center.y)
        offset = CGSize(width: dx - (dx - offset.width) * ratio, height: dy - (dy - offset.height) * ratio)
        magnification = newZoom
        if anchor == nil { canvasFocused = true }
    }

    private func resetZoom() {
        cancelDrag()
        canvasFocused = true
        magnification = 1
        offset = .zero
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard canvasFocused, enabled else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if key == "z", flags == .command || flags == [.command, .shift] {
            if !event.isARepeat { edit(flags.contains(.shift) ? .redo : .undo) }
            return true
        }
        guard flags.isEmpty || flags == .shift else { return false }
        switch key {
        case "b": selectMode(.add)
        case "e": selectMode(.subtract)
        case "[" where flags.isEmpty, "]" where flags.isEmpty:
            let range = DynamicToolMaskToolbar.brushRange
            editor.brushSize = min(range.upperBound, max(range.lowerBound, editor.brushSize + (key == "[" ? -5 : 5)))
        default:
            guard panMode, flags.isEmpty else { return false }
            let step = Theme.Size.dynamicToolMaskButton
            switch Int(event.keyCode) {
            case kVK_LeftArrow: pan(CGSize(width: -step, height: 0))
            case kVK_RightArrow: pan(CGSize(width: step, height: 0))
            case kVK_UpArrow: pan(CGSize(width: 0, height: -step))
            case kVK_DownArrow: pan(CGSize(width: 0, height: step))
            default: return false
            }
        }
        return true
    }

    private func draw(_ stroke: DynamicToolMaskStroke, context: GraphicsContext, size: CGSize) {
        guard let path = stroke.path(in: size) else { return }
        var context = context
        context.blendMode = stroke.mode == .subtract ? .destinationOut : .normal
        context.fill(Path(path), with: .color(Theme.Colors.maskSelection),
            style: FillStyle(eoFill: stroke.mode == .lasso))
    }
}
