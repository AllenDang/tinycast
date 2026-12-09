import SwiftUI

struct DynamicToolCollection: View {
    let component: DynamicToolComponent
    let enabled: Bool
    let select: (String) -> Void
    let loadMore: () -> Void

    private var rows: [DynamicToolRow] { component.rows ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
            if rows.isEmpty {
                Text(component.emptyText ?? "No results").foregroundStyle(.secondary)
            } else {
                content
            }
            if component.hasMore == true {
                Button("Load More", action: loadMore).accessibilityIdentifier("tool-more-" + component.id)
            }
        }
        .disabled(!enabled)
    }

    @ViewBuilder private var content: some View {
        switch component.type {
        case .grid:
            let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: Theme.Spacing.sm),
                count: component.gridColumns ?? 3)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.sm) {
                ForEach(rows) { row in
                    button(row) {
                        VStack(spacing: Theme.Spacing.sm) {
                            rowIcon(row)
                            rowText(row, alignment: .center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(Theme.Spacing.lg)
                    }
                }
            }
        case .table:
            if let headers = component.tableHeaders {
                cells(headers, heading: true)
            }
            LazyVStack(spacing: Theme.Spacing.xxs) {
                ForEach(rows) { row in
                    button(row) { cells([row.title] + (row.cells ?? [])) }
                }
            }
        default:
            LazyVStack(spacing: Theme.Spacing.xxs) {
                ForEach(rows) { row in
                    button(row) {
                        HStack(spacing: Theme.Spacing.md) {
                            rowIcon(row)
                            rowText(row, alignment: .leading)
                            Spacer(minLength: 0)
                            if let accessory = row.accessory {
                                Text(accessory).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .padding(Theme.Spacing.md)
                    }
                }
            }
        }
    }

    private func button<Content: View>(_ row: DynamicToolRow, @ViewBuilder label: () -> Content) -> some View {
        Button { select(row.id) } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .accessibilityIdentifier("tool-row-\(component.id)-\(row.id)")
    }

    @ViewBuilder private func rowIcon(_ row: DynamicToolRow) -> some View {
        if let name = row.symbol {
            SymbolImage(name: name, size: Theme.Size.rowIcon).frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                .accessibilityHidden(true)
        }
    }

    private func rowText(_ row: DynamicToolRow, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Theme.Spacing.xxs) {
            Text(row.title).lineLimit(1)
            if let subtitle = row.subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    private func cells(_ values: [String], heading: Bool = false) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(values.indices, id: \.self) { index in
                Text(values[index])
                    .font(heading ? Theme.Typography.sectionHeader : Theme.Typography.rowTitle)
                    .foregroundStyle(heading ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Theme.Spacing.md)
    }
}
