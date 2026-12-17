import SwiftUI

struct DynamicToolTextEditor: View {
    let label: String
    @Binding var text: String
    let height: CGFloat
    @Environment(\.multilineTextAlignment) private var textAlignment
    @FocusState private var isFocused: Bool

    var body: some View {
        let border = RoundedRectangle(cornerRadius: Theme.Radius.card)
        TextEditor(text: $text)
            .font(Theme.Typography.rowTitle)
            .scrollContentBackground(.hidden)
            .focused($isFocused)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.md)
            .frame(height: height)
            .background {
                border.fill(Theme.Colors.cardFill)
                    .onTapGesture { isFocused = true }
            }
            .overlay { border.strokeBorder(Theme.Colors.border).allowsHitTesting(false) }
            .overlay(alignment: placeholderAlignment) {
                if text.isEmpty {
                    Text(label)
                        .font(Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .padding(.horizontal, Theme.Size.dynamicToolEditorTextInset + Theme.Spacing.sm)
                        .padding(.top, Theme.Spacing.md)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Text(label))
    }

    private var placeholderAlignment: Alignment {
        switch textAlignment {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }
}
