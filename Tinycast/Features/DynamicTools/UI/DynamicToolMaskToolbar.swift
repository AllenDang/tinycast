import SwiftUI

struct DynamicToolMaskToolbar: View {
    static let brushRange: ClosedRange<Double> = 1...200
    static let zoomRange: ClosedRange<CGFloat> = 0.1...5

    @Bindable var editor: DynamicToolMaskSession
    let isPanning: Bool
    let zoom: CGFloat
    let enabled: Bool
    let select: (DynamicToolMaskStroke.Mode) -> Void
    let togglePan: () -> Void
    let edit: (DynamicToolMaskHistory.Edit) -> Void
    let zoomBy: (CGFloat) -> Void
    let resetZoom: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.md) {
                tools
                separator
                history
                separator
                brushSize
                separator
                zoomControls
                Spacer(minLength: 0)
                clear
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.md) { tools; separator; history }
                brushSize
                HStack { zoomControls; Spacer(minLength: 0); clear }
            }
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .disabled(!enabled)
    }

    private var tools: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            icon("paintbrush.pointed", title: "Brush", help: "Brush (B)", selected: !isPanning && editor.mode == .add) {
                select(.add)
            }
            icon("eraser", title: "Eraser", help: "Eraser (E)", selected: !isPanning && editor.mode == .subtract) {
                select(.subtract)
            }
            icon("lasso", title: "Lasso", selected: !isPanning && editor.mode == .lasso) { select(.lasso) }
            icon("hand.raised", title: "Pan", help: "Pan by dragging", selected: isPanning, action: togglePan)
        }
        .fixedSize()
    }

    private var history: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            icon("arrow.uturn.backward", title: "Undo", help: "Undo (⌘Z)") { edit(.undo) }
                .disabled(!editor.history.canUndo)
            icon("arrow.uturn.forward", title: "Redo", help: "Redo (⇧⌘Z)") { edit(.redo) }
                .disabled(!editor.history.canRedo)
        }
        .fixedSize()
    }

    private var brushSize: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text("Size").font(Theme.Typography.keyCap).accessibilityHidden(true)
            Slider(value: $editor.brushSize, in: Self.brushRange, step: 1) { Text("Brush size in source pixels") }
                .labelsHidden()
                .frame(width: Theme.Size.dynamicToolBrushSliderWidth)
                .accessibilityValue("\(Int(editor.brushSize)) pixels")
            Text("\(Int(editor.brushSize)) px")
                .font(Theme.Typography.keyCap).monospacedDigit().foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .fixedSize()
        .disabled(isPanning || editor.mode == .lasso)
    }

    private var zoomControls: some View {
        let percentage = "\(Int((zoom * 100).rounded()))%"
        return HStack(spacing: Theme.Spacing.xxs) {
            icon("minus.magnifyingglass", title: "Zoom out") { zoomBy(1 / 1.2) }
                .disabled(zoom <= Self.zoomRange.lowerBound)
            Button(action: resetZoom) {
                Text(percentage).font(Theme.Typography.keyCap.monospacedDigit())
                    .frame(width: Theme.Size.dynamicToolMaskZoomReadout, height: Theme.Size.dynamicToolMaskButton)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.borderless)
                .accessibilityLabel("Reset zoom")
                .accessibilityValue(percentage)
                .help("Reset zoom to 100% and center")
            icon("plus.magnifyingglass", title: "Zoom in") { zoomBy(1.2) }
                .disabled(zoom >= Self.zoomRange.upperBound)
        }
        .fixedSize()
    }

    private var clear: some View {
        Button {
            edit(.clear)
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                SymbolImage(name: "trash", size: Theme.Size.dynamicToolAccessorySymbol)
                Text("Clear")
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .frame(height: Theme.Size.dynamicToolMaskButton)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.Colors.destructive)
        .help("Clear mask")
        .disabled(editor.history.strokes.isEmpty && editor.history.canAddEdit)
        .fixedSize()
    }

    private var separator: some View {
        Divider().frame(height: Theme.Size.rowIcon).accessibilityHidden(true)
    }

    private func icon(
        _ symbol: String, title: String, help: String? = nil, selected: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: Theme.Size.dynamicToolAccessorySymbol)
                .frame(width: Theme.Size.dynamicToolMaskButton, height: Theme.Size.dynamicToolMaskButton)
                .background(selected ? Theme.Colors.selection : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.menu))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(help ?? title)
    }
}
