import SwiftUI

struct DynamicToolFlowLayout: Layout {
    var alignment: DynamicToolComponent.Layout.Horizontal = .leading
    var spacing = Theme.Spacing.md

    private struct Line {
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0

        mutating func append(_ size: CGSize, spacing: CGFloat) {
            width += size.width + (sizes.isEmpty ? 0 : spacing)
            height = max(height, size.height)
            sizes.append(size)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
        let lines = arrange(subviews, width: width ?? .infinity)
        let height = lines.reduce(0) { $0 + $1.height } + CGFloat(max(0, lines.count - 1)) * spacing
        return CGSize(width: width ?? lines.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var index = subviews.startIndex
        var y = bounds.minY
        for line in arrange(subviews, width: bounds.width) {
            let space = max(0, bounds.width - line.width)
            var x = bounds.minX
            switch alignment {
            case .leading: break
            case .center: x += space / 2
            case .trailing: x += space
            }
            for size in line.sizes {
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(width: size.width, height: nil))
                index = subviews.index(after: index)
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for child in subviews {
            let ideal = child.sizeThatFits(.unspecified)
            let fitted = ideal.width > width && width > 0
                ? child.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            let size = CGSize(width: min(width, fitted.width), height: fitted.height)
            if !line.sizes.isEmpty, line.width + spacing + size.width > width {
                lines.append(line)
                line = Line()
            }
            line.append(size, spacing: spacing)
        }
        if !line.sizes.isEmpty { lines.append(line) }
        return lines
    }
}
