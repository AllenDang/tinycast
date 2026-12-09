import MarkdownUI
import SwiftUI

struct DynamicToolView: View {
    let session: DynamicToolSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if let notice = session.notice {
                    Text(notice).foregroundStyle(.secondary).textSelection(.enabled)
                } else if session.state.components.isEmpty {
                    ProgressView("Waiting for the tool…")
                }
                ForEach(session.state.roots, id: \.self) { id in
                    DynamicToolElement(id: id, session: session)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.xxl)
        }
        .environment(\.openURL, OpenURLAction { _ in .discarded })
        .background(VisualEffectView(material: .contentBackground, blending: .behindWindow).ignoresSafeArea())
    }
}

private struct DynamicToolElement: View {
    let id: String
    let session: DynamicToolSession

    var body: some View {
        if let component = session.state.component(id: id) { element(component) }
    }

    @ViewBuilder
    private func element(_ component: DynamicToolComponent) -> some View {
        let enabled = session.isConnected && component.disabled != true
        switch component.type {
        case .text, .multiline:
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(component.label ?? "Input").font(Theme.Typography.sectionHeader)
                TextField(component.label ?? "Input", text: textInput,
                    axis: component.type == .multiline ? .vertical : .horizontal)
                    .lineLimit(component.type == .multiline ? 3...8 : 1...1)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("tool-input-" + component.id)
            }
            .disabled(!enabled)
        case .button:
            Button { session.send(component: component.id) } label: { Text(component.label ?? "Continue") }
                .accessibilityIdentifier("tool-action-" + component.id)
                .disabled(!enabled)
        case .search:
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(component.label ?? "Search", text: textInput)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("tool-input-" + id)
            }
            .disabled(!enabled)
        case .password:
            SecureField(component.label ?? "Password", text: textInput)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("tool-input-" + id)
                .disabled(!enabled)
        case .date:
            if let date = component.value?.text.flatMap(DynamicToolDate.date(from:)) {
                DatePicker(component.label ?? "Date", selection: binding(fallback: date,
                    read: { $0.text.flatMap(DynamicToolDate.date(from:)) },
                    make: { .text(DynamicToolDate.string(from: $0)) }), displayedComponents: .date)
                    .environment(\.timeZone, .gmt)
                    .environment(\.calendar, DynamicToolDate.calendar)
                    .datePickerStyle(.field)
                    .accessibilityIdentifier("tool-input-" + id)
                    .disabled(!enabled)
            }
        case .markdown:
            if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
            Markdown(component.text ?? "")
                .markdownImageProvider(DisabledToolImages())
                .markdownInlineImageProvider(DisabledToolImages())
                .textSelection(.enabled)
        case .progress:
            if let progress = component.progress {
                ProgressView(value: progress) { Text(component.label ?? "Progress") }
            } else {
                ProgressView { Text(component.label ?? "Progress") }
            }
        case .label:
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(component.label ?? "").font(Theme.Typography.sectionHeader)
                if let text = component.text {
                    Text(text).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        case .divider:
            Divider()
        case .toggle:
            Toggle(component.label ?? "", isOn: binding(fallback: false, read: { $0.flag }, make: DynamicToolValue.flag))
                .toggleStyle(.switch)
                .accessibilityIdentifier("tool-input-" + id)
                .disabled(!enabled)
        case .picker:
            let options = component.options ?? []
            Picker(component.label ?? "", selection: binding(
                fallback: options.first?.id ?? "", read: { $0.text }, make: DynamicToolValue.text
            )) {
                ForEach(options) { option in Text(option.label).tag(option.id) }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("tool-input-" + id)
            .disabled(!enabled)
        case .stepper:
            if let bounds = component.numberRange {
                Stepper(value: binding(fallback: bounds.lowerBound, read: { $0.number }, make: DynamicToolValue.number),
                    in: bounds) {
                    LabeledContent(component.label ?? "", value: (session.state.inputs[id]?.number ?? bounds.lowerBound).formatted())
                }
                .accessibilityIdentifier("tool-input-" + id)
                .disabled(!enabled)
            }
        case .section:
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
                children(component)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.lg)
            .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        case .row:
            HStack(alignment: .top, spacing: Theme.Spacing.lg) { children(component) }
        case .list, .grid, .table:
            DynamicToolCollection(component: component, enabled: enabled,
                select: { session.send(component: id, row: $0) }, loadMore: { session.loadMore(component: id) })
        case .metadata:
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
                ForEach(component.metadata ?? []) { item in
                    LabeledContent { Text(item.value).textSelection(.enabled) } label: { Text(item.label) }
                }
            }
        case .image:
            DynamicToolImage(id: id, bytes: component.image, label: component.label)
        }
    }

    private var textInput: Binding<String> {
        binding(fallback: "", read: { $0.text }, make: DynamicToolValue.text)
    }

    private func children(_ component: DynamicToolComponent) -> some View {
        ForEach(component.children ?? [], id: \.self) { child in
            DynamicToolElement(id: child, session: session)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func binding<Value>(
        fallback: Value, read: @escaping (DynamicToolValue) -> Value?, make: @escaping (Value) -> DynamicToolValue
    ) -> Binding<Value> {
        Binding(get: { session.state.inputs[id].flatMap(read) ?? fallback }, set: { session.edit(make($0), id: id) })
    }
}

private struct DisabledToolImages: ImageProvider, InlineImageProvider {
    func makeImage(url: URL?) -> some View { EmptyView() }
    func image(with url: URL, label: String) async throws -> Image { throw URLError(.unsupportedURL) }
}
