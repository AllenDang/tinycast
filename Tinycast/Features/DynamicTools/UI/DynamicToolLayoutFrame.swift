import SwiftUI

struct DynamicToolLayoutFrame<Content: View>: View {
    let layout: DynamicToolComponent.Layout?
    let alignment: Alignment
    var label: String?
    var defaultCard = false
    var clipsSurface = false
    @ViewBuilder let content: Content

    var body: some View {
        Group {
            if let label {
                VStack(alignment: alignment.horizontal, spacing: Theme.Spacing.xs) {
                    Text(label).font(Theme.Typography.sectionHeader)
                        .frame(maxWidth: layout?.maxWidth.map { CGFloat($0) }, alignment: alignment)
                    surface
                }
            } else {
                surface
            }
        }
    }

    private var paddedContent: some View {
        let padding = defaultCard ? Theme.Spacing.lg : 0
        return content
            .fixedSize(horizontal: layout?.width == .fit && layout?.maxWidth == nil, vertical: false)
            .padding(.horizontal, (layout?.paddingHorizontal ?? layout?.padding)?.points ?? padding)
            .padding(.vertical, (layout?.paddingVertical ?? layout?.padding)?.points ?? padding)
    }

    @ViewBuilder private var viewport: some View {
        if let height = layout?.height {
            ScrollView { paddedContent }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(height))
        } else {
            paddedContent
        }
    }

    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        let sized = viewport
            .frame(minWidth: layout?.minWidth.map { CGFloat($0) },
                maxWidth: layout?.maxWidth.map { CGFloat($0) } ?? (layout?.width == .fill ? .infinity : nil),
                minHeight: layout?.minHeight.map { CGFloat($0) }, alignment: alignment)
            .background {
                if defaultCard { shape.fill(Theme.Colors.cardFill).allowsHitTesting(false) }
            }
        return Group {
            if clipsSurface {
                sized.clipShape(shape).contentShape(shape)
            } else {
                sized
            }
        }
            .overlay {
                if let surface = layout?.surface, surface != .flat {
                    let dashes = surface == .dashed ? [Theme.Spacing.xs, Theme.Spacing.xs] : []
                    shape.strokeBorder(Theme.Colors.border, style: StrokeStyle(dash: dashes))
                        .allowsHitTesting(false)
                }
            }
    }
}

struct DynamicToolActionButton: View {
    let title: String
    var layout: DynamicToolComponent.Layout?
    var prominent = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let button = Button(title, action: action)
        if let layout {
            button.buttonStyle(FramedToolActionStyle(layout: layout, prominent: prominent, hovered: hovered))
                .onHover { value in
                    let highlight = value && !prominent && (layout.surface == .flat || layout.surface == .dashed)
                    if hovered != highlight { hovered = highlight }
                }
        } else if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button
        }
    }
}

private struct FramedToolActionStyle: ButtonStyle {
    let layout: DynamicToolComponent.Layout
    let prominent: Bool
    let hovered: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        var frame = layout
        frame.padding = layout.padding ?? .sm
        frame.surface = layout.surface ?? .bordered
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        return DynamicToolLayoutFrame(layout: frame, alignment: .center) {
            configuration.label.lineLimit(1)
                .foregroundStyle(enabled ? Color.primary : Theme.Colors.textTertiary)
        }
        .background(fill, in: shape)
        .overlay { if configuration.isPressed { shape.fill(Theme.Colors.selection).allowsHitTesting(false) } }
        .contentShape(shape)
    }

    private var fill: Color {
        if !prominent && (layout.surface == .flat || layout.surface == .dashed) {
            return enabled && hovered ? Theme.Colors.rowHover : .clear
        }
        return prominent && enabled ? .accentColor : Theme.Colors.controlSurface
    }
}

extension DynamicToolComponent.Layout {
    var sizesActionSurface: Bool {
        width == .fill || minWidth != nil || maxWidth != nil || minHeight != nil || surface != nil
    }

    func exactImageViewport(imageHeight: Int?) -> CGSize? {
        guard let minWidth, minWidth == maxWidth, let imageHeight, imageHeight == minHeight else { return nil }
        let horizontal = (paddingHorizontal ?? padding)?.points ?? 0
        let vertical = (paddingVertical ?? padding)?.points ?? 0
        return CGSize(width: max(0, CGFloat(minWidth) - 2 * horizontal),
            height: max(0, CGFloat(imageHeight) - 2 * vertical))
    }
}

extension DynamicToolComponent.Layout.Spacing {
    var points: CGFloat {
        switch self {
        case .none: 0
        case .xs: Theme.Spacing.xs
        case .sm: Theme.Spacing.sm
        case .md: Theme.Spacing.md
        case .lg: Theme.Spacing.lg
        case .xl: Theme.Spacing.xl
        case .xxl: Theme.Spacing.xxl
        }
    }
}
