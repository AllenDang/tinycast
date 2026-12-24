import MarkdownUI
import SwiftUI

struct DynamicToolView: View {
    let session: DynamicToolSession
    var dialogID: String?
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

    private var dialog: DynamicToolDialog? {
        guard let dialogID, session.presentedDialog?.id == dialogID else { return nil }
        return session.presentedDialog
    }

    private var roots: [String] { dialogID == nil ? session.render.roots : dialog?.roots ?? [] }
    private var footer: String? { dialogID == nil ? session.render.footer : dialog?.footer }
    private var centersBody: Bool { dialogID == nil && session.render.bodyAlignment == .center }
    private var streamsToBottom: Bool { dialogID == nil && session.render.followsBottom }

    var body: some View {
        VStack(spacing: 0) {
            if let fillRoot = dialog?.fillRoot {
                remainingViewport(fillRoot: fillRoot)
            } else {
                scrollContent
            }
            if let footer {
                Divider()
                DynamicToolElement(id: footer, session: session)
                    .padding(Theme.Spacing.xxl)
            }
        }
        .allowsHitTesting(dialogID != nil || session.presentedDialog == nil)
        .accessibilityHidden(dialogID == nil && session.presentedDialog != nil)
        .environment(\.openURL, OpenURLAction { _ in .discarded })
        .background(VisualEffectView(material: .contentBackground, blending: .behindWindow).ignoresSafeArea())
        .background {
            if dialogID == nil {
                DynamicToolDialogAttachment(session: session, dialog: session.presentedDialog)
                    .frame(width: 0, height: 0)
            }
        }
    }

    private func remainingViewport(fillRoot: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if let notice = session.notice {
                Text(notice).foregroundStyle(.secondary).textSelection(.enabled)
                    .layoutPriority(1)
            }
            ForEach(roots, id: \.self) { id in
                if id == fillRoot {
                    Color.clear.overlay {
                        DynamicToolElement(id: id, session: session, positionsInSlot: false, fillsViewport: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .clipped()
                } else {
                    DynamicToolElement(id: id, session: session)
                        .layoutPriority(1)
                }
            }
        }
        .padding(Theme.Spacing.xxl)
    }

    @ViewBuilder
    private var scrollContent: some View {
        if centersBody {
            GeometryReader { geometry in scrollContent(viewport: geometry.size) }
        } else {
            scrollContent(viewport: nil)
        }
    }

    private func scrollContent(viewport: CGSize?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(viewport == nil ? .vertical : [.vertical, .horizontal]) {
                if let viewport {
                    DynamicToolCenteredViewport(viewport: viewport) { scrollableBody }
                } else {
                    scrollableBody
                }
            }
            .onChange(of: streamsToBottom, initial: true) { _, enabled in
                followsBottom = true
                if enabled { followContent(proxy) }
            }
            .onScrollPhaseChange { _, phase in
                isUserScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: ScrollMetrics.self, of: ScrollMetrics.init) { previous, current in
                guard streamsToBottom else { return }
                let resized = current.height != previous.height || current.viewport != previous.viewport
                if resized, followsBottom, !isUserScrolling {
                    followContent(proxy)
                } else if !resized || isUserScrolling {
                    followsBottom = current.nearBottom
                }
            }
        }
    }

    private var scrollableBody: some View {
        VStack(spacing: 0) {
            content
            if streamsToBottom {
                Color.clear.frame(height: 1).id(ScrollTarget.bottom).accessibilityHidden(true)
            }
        }
    }

    private var content: some View {
        VStack(alignment: centersBody ? .center : .leading, spacing: Theme.Spacing.lg) {
            if let notice = session.notice {
                Text(notice).foregroundStyle(.secondary).textSelection(.enabled)
            } else if !session.render.initialized {
                ProgressView("Waiting for the tool…")
            }
            ForEach(roots, id: \.self) { id in
                DynamicToolElement(id: id, session: session)
            }
        }
        .frame(maxWidth: centersBody ? nil : .infinity, alignment: centersBody ? .center : .leading)
        .padding(Theme.Spacing.xxl)
    }

    private func followContent(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            guard session.render.followsBottom, followsBottom, !isUserScrolling else { return }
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
    var fillsViewport = false
    @FocusState private var isTextEntryFocused: Bool
    @Environment(\.controlSize) private var controlSize
    @Environment(\.dynamicToolStackScope) private var stackScope
    @Environment(\.dynamicToolRenderProbe) private var renderProbe

    var body: some View {
        if let component = observedComponent {
            let align = component.layout?.alignment ?? inheritedAlignment
            let contents = measuredElement(component)
            Group {
                if positionsInSlot && (fillsSlot || align != nil || component.layout?.width == .fill) {
                    contents.frame(maxWidth: .infinity, alignment: (align ?? .leading).frame)
                } else {
                    contents
                }
            }
            .id(component.type)
            .modifier(DynamicToolStackAXTarget(id: id, active: component.childIDs.isEmpty && component.type != .image))
            .allowsHitTesting(stackScope == nil || component.isInteractive || component.dropTarget != nil || !component.childIDs.isEmpty)
        }
    }

    private var observedComponent: DynamicToolComponent? {
        renderProbe?.record(id, .body)
        return session.render.node(id)?.component
    }

    @ViewBuilder
    private func measuredElement(_ component: DynamicToolComponent) -> some View {
        if let renderProbe {
            DynamicToolLayoutProbe(id: id, probe: renderProbe) { sizedElement(component) }
        } else {
            sizedElement(component)
        }
    }

    @ViewBuilder
    private func sizedElement(_ component: DynamicToolComponent) -> some View {
        let layout = elementLayout(component)
        let alignment = (layout?.alignment ?? inheritedAlignment ?? .leading).frame
        if usesContainerViewport(component) {
            let frame = DynamicToolLayoutFrame(layout: layout, alignment: alignment,
                label: component.label, defaultCard: component.type == .section && layout?.surface == nil) {
                styledElement(component)
            }
            withDropTarget(component, content: frame)
        } else if actionLayout(component) != nil {
            styledElement(component)
        } else if let layout {
            DynamicToolLayoutFrame(layout: layout, alignment: alignment,
                clipsSurface: component.type == .stack && layout.surface != nil && layout.surface != .flat) {
                styledElement(component)
            }
        } else {
            element(component)
        }
    }

    private func elementLayout(_ component: DynamicToolComponent) -> DynamicToolComponent.Layout? {
        guard fillsViewport, component.type == .image else { return component.layout }
        var layout = component.layout
        layout?.width = nil
        layout?.minWidth = nil
        layout?.maxWidth = nil
        layout?.minHeight = nil
        return layout
    }

    private func usesContainerViewport(_ component: DynamicToolComponent) -> Bool {
        component.type == .flow || (component.type == .section
            && (component.layout?.height != nil || component.layout?.surface != nil))
    }

    private func actionLayout(_ component: DynamicToolComponent) -> DynamicToolComponent.Layout? {
        guard component.type == .button || (component.type == .filePicker && component.filePickerStyle == .compact),
            let layout = component.layout, layout.sizesActionSurface else { return nil }
        return layout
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
            textField(component).disabled(!enabled)
        case .button:
            DynamicToolActionButton(title: component.label ?? "Continue", layout: actionLayout(component),
                prominent: component.buttonStyle == .prominent) { session.send(component: id) }
                .accessibilityIdentifier("tool-action-" + id)
                .disabled(!enabled || !session.canActivateButton(id: id))
        case .search:
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(component.label ?? "Search", text: textInput)
                    .focused($isTextEntryFocused)
                    .dynamicToolInitialFocus($isTextEntryFocused, request: requestInitialFocus)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("tool-input-" + id)
            }
            .disabled(!enabled)
        case .password:
            SecureField(component.label ?? "Password", text: textInput)
                .focused($isTextEntryFocused)
                .dynamicToolInitialFocus($isTextEntryFocused, request: requestInitialFocus)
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
                if let badge = component.badge {
                    DynamicToolBadge(title: component.label ?? "", badge: badge)
                } else {
                    Text(component.label ?? "").font(Theme.Typography.sectionHeader)
                }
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
            DynamicToolChoiceField(title: component.label ?? "", options: options, selection: binding(
                fallback: options.first?.id ?? "", read: { $0.text }, make: DynamicToolValue.text),
                menu: component.pickerStyle == .menu, labelAbove: component.labelPlacement == .above)
            .accessibilityIdentifier("tool-input-" + id)
            .disabled(!enabled)
        case .stepper:
            if let bounds = component.numberRange {
                DynamicToolStepperField(title: component.label ?? "", bounds: bounds,
                    value: binding(fallback: bounds.lowerBound, read: { $0.number }, make: DynamicToolValue.number),
                    labelAbove: component.labelPlacement == .above)
                .accessibilityIdentifier("tool-input-" + id)
                .disabled(!enabled)
            }
        case .section:
            section(component)
        case .row:
            row(component)
        case .flow:
            flow(component)
        case .stack:
            if let width = component.width, let height = component.height, let layers = component.layers {
                let nodes = session.render.subtree(id)
                let accessibilityIDs = Set(nodes.map(\.id) + nodes.compactMap { $0.accessoryAction?.id })
                DynamicToolStack(id: id, size: CGSize(width: width, height: height), layers: layers,
                    accessibilityIDs: accessibilityIDs, isInteractive: { child in
                        session.render.subtree(child).contains { $0.isInteractive || $0.dropTarget != nil }
                    }, content: { child in
                        DynamicToolElement(id: child, session: session, positionsInSlot: false)
                    })
            }
        case .list, .grid, .table:
            DynamicToolCollection(component: component, enabled: enabled && session.canSendActions,
                select: { session.send(component: id, row: $0) },
                loadMore: { session.loadMore(component: id) })
        case .metadata:
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
                ForEach(component.metadata ?? []) { item in
                    LabeledContent { Text(item.value).textSelection(.enabled) } label: { Text(item.label) }
                }
            }
        case .image:
            let action: (() -> Void)? = component.isActivatable ? { session.send(component: id) } : nil
            let height = component.imageHeight ?? Int(Theme.Size.dynamicToolImageHeight)
            let pixels = DynamicToolImageFileLoader.pixelBudget(maxWidth: component.layout?.maxWidth, imageHeight: height)
            let file = component.imageSource.map { source in
                DynamicToolImage.FileInput(source: source, pixels: pixels) { pixels in
                    try await session.loadImage(source, componentID: id, pixels: pixels)
                }
            }
            DynamicToolImage(id: id, bytes: component.image, label: component.label,
                maximumHeight: CGFloat(height),
                onActivate: action, activationEnabled: enabled && session.canSendActions,
                drag: component.draggable == true && enabled ? { session.componentDrag(expected: component) } : nil,
                accessoryAction: component.accessoryAction,
                onAccessoryActivate: { accessoryID in
                    session.send(accessory: accessoryID, expected: component)
                }, file: file, hoverLabel: component.hoverLabel,
                viewport: component.layout?.exactImageViewport(imageHeight: component.imageHeight),
                fitsViewport: fillsViewport)
        case .filePicker:
            if let selection = component.selection {
                DynamicToolFilePicker(id: id, label: component.label ?? "File", selection: selection, session: session,
                    compact: component.filePickerStyle == .compact, actionLayout: actionLayout(component))
                    .id(selection)
                    .disabled(!enabled)
            }
        case .imageMask:
            if let editor = session.maskEditor(id: id) {
                DynamicToolMaskCanvas(label: component.label ?? "Mask", editor: editor,
                    height: component.canvasHeight.map { CGFloat($0) } ?? Theme.Size.dynamicToolImageHeight,
                    enabled: enabled && session.canEditMask) { edit in session.editMask(edit, editor: editor) }
                    .id(ObjectIdentifier(editor))
            }
        }
    }

    private func textField(_ component: DynamicToolComponent) -> some View {
        let label = component.label ?? "Input"
        let submit: (() -> Void)? = component.submitOnEnter == true && component.disabled != true
            ? { session.send(component: id) } : nil
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if component.showLabel != false {
                Text(label).font(Theme.Typography.sectionHeader)
            }
            Group {
                if let height = component.editorHeight {
                    DynamicToolTextEditor(label: label, text: textInput, height: CGFloat(height), submit: submit,
                        requestInitialFocus: requestInitialFocus)
                } else {
                    DynamicToolTextField(label: label, text: textInput, multiline: component.type == .multiline,
                        submit: submit, requestInitialFocus: requestInitialFocus)
                }
            }
            .accessibilityIdentifier("tool-input-" + id)
        }
    }

    private func requestInitialFocus() -> Bool { session.takeInitialFocus(for: id) }

    @ViewBuilder
    private func section(_ component: DynamicToolComponent) -> some View {
        let alignment = (component.layout?.alignment ?? .leading).frame
        let spacing = component.layout?.spacing?.points ?? Theme.Spacing.md
        let viewport = usesContainerViewport(component)
        let column = VStack(alignment: alignment.horizontal, spacing: spacing) {
            if !viewport, let label = component.label { Text(label).font(Theme.Typography.sectionHeader) }
            ForEach(component.children ?? [], id: \.self) { child in
                let fills = component.layout?.width != .fit
                DynamicToolElement(id: child, session: session, fillsSlot: fills, positionsInSlot: fills,
                    inheritedAlignment: component.layout?.alignment)
            }
        }
        .frame(maxWidth: component.layout?.width == .fit ? nil : .infinity, alignment: alignment)
        if viewport {
            column
        } else {
            withDropTarget(component, content: column.padding(Theme.Spacing.lg).background {
                RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.Colors.cardFill).allowsHitTesting(false)
            })
        }
    }

    private func flow(_ component: DynamicToolComponent) -> some View {
        DynamicToolFlowLayout(alignment: component.layout?.alignment ?? inheritedAlignment ?? .leading,
            spacing: component.layout?.spacing?.points ?? Theme.Spacing.md) {
            ForEach(component.children ?? [], id: \.self) { child in
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    DynamicToolElement(id: child, session: session, positionsInSlot: false)
                }
            }
        }
    }

    @ViewBuilder
    private func withDropTarget(_ component: DynamicToolComponent, content: some View) -> some View {
        if let target = component.dropTarget {
            content.modifier(DynamicToolDropTarget(id: id, mode: target, session: session))
        } else {
            content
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
        Binding(get: { session.render.node(id)?.value.flatMap(read) ?? fallback }, set: { session.edit(make($0), id: id) })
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
