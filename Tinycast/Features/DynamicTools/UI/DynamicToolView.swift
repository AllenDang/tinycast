import MarkdownUI
import SwiftUI

struct DynamicToolView: View {
    let session: DynamicToolSession
    @State private var followsBottom = true
    @State private var isUserScrolling = false

    private enum ScrollTarget { case bottom }

    private struct ScrollMetrics: Equatable {
        let height: CGFloat
        let viewport: CGFloat
        let nearBottom: Bool

        init(_ geometry: ScrollGeometry) {
            height = geometry.contentSize.height + geometry.contentInsets.bottom
            viewport = geometry.containerSize.height
            nearBottom = height - geometry.contentOffset.y - viewport <= Theme.Spacing.xxl
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            scrollContent
            if let footer = session.state.footer {
                Divider()
                DynamicToolElement(id: footer, session: session)
                    .padding(Theme.Spacing.xxl)
            }
        }
        .environment(\.openURL, OpenURLAction { _ in .discarded })
        .background(VisualEffectView(material: .contentBackground, blending: .behindWindow).ignoresSafeArea())
    }

    private var scrollContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    content
                    Color.clear.frame(height: 1).id(ScrollTarget.bottom).accessibilityHidden(true)
                }
            }
            .onChange(of: session.state.followsBottom, initial: true) { _, enabled in
                followsBottom = true
                if enabled { followContent(proxy) }
            }
            .onScrollPhaseChange { _, phase in
                isUserScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: ScrollMetrics.self, of: ScrollMetrics.init) { previous, current in
                guard session.state.followsBottom else { return }
                let resized = current.height != previous.height || current.viewport != previous.viewport
                if resized, followsBottom, !isUserScrolling {
                    followContent(proxy)
                } else if !resized || isUserScrolling {
                    followsBottom = current.nearBottom
                }
            }
        }
    }

    private var content: some View {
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

    private func followContent(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            guard session.state.followsBottom, followsBottom, !isUserScrolling else { return }
            proxy.scrollTo(ScrollTarget.bottom, anchor: .bottom)
        }
    }
}

private struct DynamicToolElement: View {
    let id: String
    let session: DynamicToolSession
    var fillsSlot = false
    var positionsInSlot = true
    var inheritedAlignment: DynamicToolComponent.Layout.Horizontal?
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        if let component = session.state.component(id: id) {
            let align = component.layout?.alignment ?? inheritedAlignment
            let contents = sizedElement(component)
            if positionsInSlot && (fillsSlot || align != nil || component.layout?.width == .fill) {
                contents.frame(maxWidth: .infinity, alignment: (align ?? .leading).frame)
            } else {
                contents
            }
        }
    }

    @ViewBuilder
    private func sizedElement(_ component: DynamicToolComponent) -> some View {
        if let layout = component.layout {
            let alignment = (layout.alignment ?? inheritedAlignment ?? .leading).frame
            styledElement(component)
                .fixedSize(horizontal: layout.width == .fit && layout.maxWidth == nil, vertical: false)
                .padding(.horizontal, (layout.paddingHorizontal ?? layout.padding)?.points ?? 0)
                .padding(.vertical, (layout.paddingVertical ?? layout.padding)?.points ?? 0)
                .frame(minWidth: layout.minWidth.map { CGFloat($0) },
                    maxWidth: layout.maxWidth.map { CGFloat($0) } ?? (layout.width == .fill ? .infinity : nil),
                    minHeight: layout.minHeight.map { CGFloat($0) }, alignment: alignment)
        } else {
            element(component)
        }
    }

    @ViewBuilder
    private func styledElement(_ component: DynamicToolComponent) -> some View {
        if let textAlignment = component.layout?.textAlignment {
            element(component).multilineTextAlignment(textAlignment.text)
        } else {
            element(component)
        }
    }

    @ViewBuilder
    private func element(_ component: DynamicToolComponent) -> some View {
        let enabled = session.isConnected && component.disabled != true
        switch component.type {
        case .text, .multiline:
            let label = component.label ?? "Input"
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if component.showLabel != false {
                    Text(label).font(Theme.Typography.sectionHeader)
                }
                TextField(label, text: textInput,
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
            progressIndicator(component)
                .controlSize(component.controlSize?.swiftUI ?? controlSize)
        case .label:
            VStack(alignment: component.layout?.textAlignment?.frame.horizontal ?? .leading,
                spacing: Theme.Spacing.xs) {
                Text(component.label ?? "").font(Theme.Typography.sectionHeader)
                if let text = component.text {
                    Text(text).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        case .divider:
            Divider()
        case .spacer:
            Spacer(minLength: 0)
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
            let alignment = (component.layout?.alignment ?? .leading).frame
            VStack(alignment: alignment.horizontal, spacing: component.layout?.spacing?.points ?? Theme.Spacing.md) {
                if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
                ForEach(component.children ?? [], id: \.self) { child in
                    let fills = component.layout?.width != .fit
                    DynamicToolElement(id: child, session: session, fillsSlot: fills, positionsInSlot: fills,
                        inheritedAlignment: component.layout?.alignment)
                }
            }
            .frame(maxWidth: component.layout?.width == .fit ? nil : .infinity, alignment: alignment)
            .padding(Theme.Spacing.lg)
            .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        case .row:
            row(component)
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

    @ViewBuilder
    private func progressIndicator(_ component: DynamicToolComponent) -> some View {
        let label = Text(component.label ?? "Progress")
        if component.showLabel == false {
            Group {
                if let progress = component.progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView().progressViewStyle(.circular)
                }
            }
            .accessibilityLabel(label)
        } else if let progress = component.progress {
            ProgressView(value: progress) { label }
        } else {
            ProgressView { label }.progressViewStyle(.circular)
        }
    }

    private var textInput: Binding<String> {
        binding(fallback: "", read: { $0.text }, make: DynamicToolValue.text)
    }

    private func row(_ component: DynamicToolComponent) -> some View {
        let layout = component.layout
        let distribution = layout?.distribution ?? .equal
        let children = component.children ?? []
        return HStack(alignment: (layout?.verticalAlignment ?? .top).stack,
            spacing: layout?.spacing?.points ?? Theme.Spacing.lg) {
            ForEach(children, id: \.self) { child in
                if distribution == .spaceBetween, child != children.first { Spacer(minLength: 0) }
                DynamicToolElement(id: child, session: session, fillsSlot: distribution == .equal,
                    positionsInSlot: distribution == .equal)
            }
        }
        .frame(maxWidth: layout?.width == .fit ? nil : .infinity, alignment: distribution.frame)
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

private extension DynamicToolComponent.ProgressControlSize {
    var swiftUI: ControlSize {
        switch self {
        case .mini: .mini
        case .small: .small
        case .regular: .regular
        case .large: .large
        case .extraLarge: .extraLarge
        }
    }
}

private extension DynamicToolComponent.Layout.Horizontal {
    var frame: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var text: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

private extension DynamicToolComponent.Layout.Vertical {
    var stack: VerticalAlignment {
        switch self {
        case .top: .top
        case .center: .center
        case .bottom: .bottom
        case .firstTextBaseline: .firstTextBaseline
        case .lastTextBaseline: .lastTextBaseline
        }
    }
}

private extension DynamicToolComponent.Layout.Distribution {
    var frame: Alignment {
        switch self {
        case .equal, .leading, .spaceBetween: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

private extension DynamicToolComponent.Layout.Spacing {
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
