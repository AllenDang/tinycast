import SwiftUI

struct DynamicToolDialogHeader: View {
    let title: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Text(title).font(.headline)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Close", action: dismiss)
                .accessibilityIdentifier("tool-dialog-close")
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.md)
    }
}
