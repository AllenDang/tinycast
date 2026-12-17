import SwiftUI

struct DynamicToolBadge: View {
    let title: String
    let badge: DynamicToolComponent.Badge

    var body: some View {
        Text(title)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xxs)
            .background {
                Capsule().fill(.black.opacity(Theme.Colors.dynamicToolBadgeDimming))
                    .overlay { Capsule().fill(tint.opacity(Theme.Colors.dynamicToolBadgeTint)) }
            }
    }

    private var tint: Color {
        switch badge {
        case .neutral: .white
        case .accent: .accentColor
        case .success: Theme.Colors.success
        case .destructive: Theme.Colors.destructive
        }
    }
}

struct DynamicToolImageHoverCaption: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .lineLimit(2)
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .background(.black.opacity(Theme.Colors.dynamicToolImageScrimDimming))
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct DynamicToolCenteredViewport: Layout {
    let viewport: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let body = subviews.first else { return viewport }
        let content = body.sizeThatFits(ProposedViewSize(width: viewport.width, height: nil))
        let width = max(viewport.width, content.width)
        let height = width == viewport.width ? content.height
            : body.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: max(viewport.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
            proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
