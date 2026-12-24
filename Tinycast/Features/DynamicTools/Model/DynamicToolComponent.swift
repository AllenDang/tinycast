import Foundation

struct DynamicToolRow: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    var subtitle: String?
    var symbol: String?
    var accessory: String?
    var cells: [String]?

    var isValid: Bool {
        DynamicToolManifest.isIdentifier(id) && (1...512).contains(title.utf8.count)
            && (subtitle?.utf8.count ?? 0) <= 1024 && (accessory?.utf8.count ?? 0) <= 160
            && (symbol.map(DynamicToolManifest.isIdentifier) ?? true)
            && (cells?.allSatisfy { $0.utf8.count <= 512 } ?? true)
    }
}

struct DynamicToolMetadata: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let value: String

    var isValid: Bool {
        DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(label) && value.utf8.count <= 1024
    }
}

struct DynamicToolOption: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String

    var isValid: Bool { DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(label) }
}

struct DynamicToolComponent: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case text, multiline, button, markdown, list, progress
        case label, divider, toggle, picker, stepper, section, row
        case search, password, date, grid, table, metadata, image, spacer
        case filePicker, imageMask
        case flow, stack
    }

    enum ProgressControlSize: String, Codable, Sendable { case mini, small, regular, large, extraLarge }
    enum PickerStyle: String, Codable, Sendable { case menu }
    enum LabelPlacement: String, Codable, Sendable { case above }
    enum ButtonStyle: String, Codable, Sendable { case prominent }
    enum FilePickerStyle: String, Codable, Sendable { case compact }
    enum DropTarget: String, Codable, Sendable { case images, imagesAndItems }
    enum Badge: String, Codable, Sendable { case neutral, accent, success, destructive }

    struct Layer: Codable, Equatable, Identifiable, Sendable {
        enum Anchor: String, Codable, Sendable { case center, topLeading, bottomLeading, bottomTrailing, fill }
        enum Reveal: String, Codable, Sendable { case hover }

        let id: String
        var anchor: Anchor?
        var reveal: Reveal?
    }

    struct AccessoryAction: Codable, Equatable, Sendable {
        let id: String
        let label: String
        let symbol: String

        var isValid: Bool {
            DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(label)
                && DynamicToolManifest.isIdentifier(symbol)
        }
    }

    struct Layout: Codable, Equatable, Sendable {
        enum Horizontal: String, Codable, Sendable { case leading, center, trailing }
        enum Vertical: String, Codable, Sendable { case top, center, bottom, firstTextBaseline, lastTextBaseline }
        enum Distribution: String, Codable, Sendable { case equal, leading, center, trailing, spaceBetween }
        enum Width: String, Codable, Sendable { case fit, fill }
        enum Spacing: String, Codable, Sendable { case none, xs, sm, md, lg, xl, xxl }
        enum Surface: String, Codable, Sendable { case flat, bordered, dashed }

        var alignment: Horizontal?
        var textAlignment: Horizontal?
        var verticalAlignment: Vertical?
        var distribution: Distribution?
        var spacing: Spacing?
        var padding: Spacing?
        var paddingHorizontal: Spacing?
        var paddingVertical: Spacing?
        var width: Width?
        var minWidth: Int?
        var maxWidth: Int?
        var minHeight: Int?
        var height: Int?
        var surface: Surface?

        func isValid(for type: Kind) -> Bool {
            (type == .row || (verticalAlignment == nil && distribution == nil))
                && (spacing == nil || type == .row || type == .section || type == .flow)
                && (minWidth.map { (0...1600).contains($0) } ?? true)
                && (maxWidth.map { (1...1600).contains($0) && $0 >= (minWidth ?? 0) } ?? true)
                && (minHeight.map { (0...800).contains($0) } ?? true)
                && (height.map { (type == .section || type == .flow) && minHeight == nil && (64...800).contains($0) } ?? true)
        }
    }

    let id: String
    let type: Kind
    var label: String?
    var text: String?
    var badge: Badge?
    var rows: [DynamicToolRow]?
    var progress: Double?
    var controlSize: ProgressControlSize?
    var showLabel: Bool?
    var disabled: Bool?
    var value: DynamicToolValue?
    var options: [DynamicToolOption]?
    var pickerStyle: PickerStyle?
    var labelPlacement: LabelPlacement?
    var buttonStyle: ButtonStyle?
    var min: Int?
    var max: Int?
    var children: [String]?
    var width: Int?
    var height: Int?
    var layers: [Layer]?
    var notifyOnChange: Bool?
    var emptyText: String?
    var hasMore: Bool?
    var gridColumns: Int?
    var dropTarget: DropTarget?
    var tableHeaders: [String]?
    var metadata: [DynamicToolMetadata]?
    var image: Data?
    var imageSource: DynamicToolImageSource?
    var imageHeight: Int?
    var activateOnClick: Bool?
    var draggable: Bool?
    var accessoryAction: AccessoryAction?
    var hoverLabel: String?
    var layout: Layout?
    var selection: DynamicToolFileSelection?
    var filePickerStyle: FilePickerStyle?
    var maskSource: DynamicToolMaskSource?
    var canvasHeight: Int?
    var editorHeight: Int?
    var submitOnEnter: Bool?

    static let maximumImageBytes = 40 * 1024
    private static let editorHeightRange = 64...320

    var isTextInput: Bool { type == .text || type == .multiline || type == .search || type == .password }
    var isHostInput: Bool { type == .filePicker || type == .imageMask }
    var debouncesChanges: Bool { type == .search || (type == .multiline && notifyOnChange == true) }
    var isDiscreteInput: Bool { type == .toggle || type == .picker || type == .stepper || type == .date || isHostInput }
    var isInput: Bool { isTextInput || isDiscreteInput }
    var isCollection: Bool { type == .list || type == .grid || type == .table }
    var isActivatable: Bool {
        type == .button || (type == .image && activateOnClick == true) || (type == .multiline && submitOnEnter == true)
    }
    var hasImage: Bool { image != nil || imageSource != nil }
    var isInteractive: Bool { isInput || isActivatable || isCollection || draggable == true || accessoryAction != nil }
    var childIDs: [String] { layers?.map(\.id) ?? children ?? [] }
    var numberRange: ClosedRange<Int>? {
        guard let min, let max, (-1_000_000...1_000_000).contains(min),
            (-1_000_000...1_000_000).contains(max), min < max else { return nil }
        return min...max
    }

    var defaultInput: DynamicToolValue? {
        if let value { return value }
        if isTextInput { return .text("") }
        switch type {
        case .toggle: return .flag(false)
        case .picker: return options?.first.map { .text($0.id) }
        case .stepper: return numberRange.map { .number($0.lowerBound) }
        case .filePicker: return selection?.emptyValue
        case .imageMask: return .text("")
        default: return nil
        }
    }

    func accepts(_ input: DynamicToolValue) -> Bool {
        switch (type, input) {
        case (_, .text(let text)) where isTextInput: return text.utf8.count <= DynamicToolViewState.maximumInput
        case (.date, .text(let text)): return DynamicToolDate.date(from: text) != nil
        case (.toggle, .flag): return true
        case (.picker, .text(let id)): return options?.contains(where: { $0.id == id }) == true
        case (.stepper, .number(let number)): return numberRange?.contains(number) == true
        case (.filePicker, _): return selection?.accepts(input) == true
        case (.imageMask, .text(let path)): return path.isEmpty || DynamicToolLocalPath.isValid(path)
        default: return false
        }
    }

    func acceptsDraft(_ input: DynamicToolValue) -> Bool {
        if type == .multiline, case .text = input { return true }
        return accepts(input)
    }

    func validate() throws {
        let needsLabel = isInput || type == .button || type == .label
        let allowsLabel = type != .divider && type != .row && type != .stack && type != .spacer
        let allowsShowLabel = type == .progress || type == .text || type == .multiline
        let validBounds = type == .stepper ? numberRange != nil : min == nil && max == nil
        guard DynamicToolManifest.isIdentifier(id), label.map(DynamicToolManifest.isLabel) ?? true,
            !needsLabel || label != nil, allowsLabel || label == nil,
            rows == nil || isCollection,
            (progress == nil && controlSize == nil) || type == .progress,
            showLabel == nil || allowsShowLabel,
            pickerStyle == nil || type == .picker,
            labelPlacement == nil || type == .stepper || (type == .picker && pickerStyle == .menu),
            buttonStyle == nil || type == .button,
            imageHeight.map({ type == .image && (16...640).contains($0) }) ?? true,
            activateOnClick == nil || type == .image,
            draggable == nil || type == .image,
            accessoryAction.map({ type == .image && $0.isValid }) ?? true,
            hoverLabel.map({ type == .image && DynamicToolManifest.isLabel($0) }) ?? true,
            badge == nil || type == .label,
            disabled == nil || isInteractive,
            text == nil || type == .markdown || type == .label,
            (text?.utf8.count ?? 0) <= 256 * 1024,
            progress.map({ (0...1).contains($0) }) ?? true,
            value.map({ !isHostInput && accepts($0) }) ?? true,
            (type == .filePicker) == (selection != nil),
            filePickerStyle == nil || type == .filePicker,
            dropTarget == nil || type == .section || type == .flow,
            (type == .imageMask) == (maskSource != nil), maskSource?.isValid ?? true,
            canvasHeight.map({ type == .imageMask && (120...640).contains($0) }) ?? true,
            editorHeight.map({ type == .multiline && Self.editorHeightRange.contains($0) }) ?? true,
            submitOnEnter == nil || type == .multiline,
            notifyOnChange == nil || isDiscreteInput || type == .multiline,
            type != .date || value != nil,
            validBounds, layout.map({ $0.isValid(for: type) }) ?? true,
            (emptyText == nil && hasMore == nil) || isCollection,
            emptyText.map(DynamicToolManifest.isLabel) ?? true
        else { throw invalid }
        try validateContent()
        if let options {
            guard type == .picker, (1...24).contains(options.count), options.allSatisfy(\.isValid),
                Set(options.map(\.id)).count == options.count else { throw invalid }
        } else if type == .picker { throw invalid }
        switch type {
        case .stack:
            guard children == nil, let width, (1...1600).contains(width), let height, (1...800).contains(height),
                let layers, (1...16).contains(layers.count), layers.allSatisfy({ DynamicToolManifest.isIdentifier($0.id) }),
                Set(childIDs).count == layers.count else { throw invalid }
        default:
            guard width == nil, height == nil, layers == nil else { throw invalid }
            let count = children?.count ?? 0
            switch type {
            case .row: guard (1...4).contains(count) else { throw invalid }
            case .section, .flow: guard (1...16).contains(count) else { throw invalid }
            default: guard children == nil else { throw invalid }
            }
        }
    }

    private func validateContent() throws {
        if let columns = gridColumns {
            guard type == .grid, (1...6).contains(columns) else { throw invalid }
        }
        if let headers = tableHeaders {
            guard type == .table, (2...6).contains(headers.count), headers.allSatisfy(DynamicToolManifest.isLabel)
            else { throw invalid }
        } else if type == .table { throw invalid }
        if let rows {
            let extraCells = (tableHeaders?.count ?? 1) - 1
            guard rows.count <= 256, rows.allSatisfy(\.isValid), Set(rows.map(\.id)).count == rows.count,
                rows.allSatisfy({ ($0.cells?.count ?? 0) == extraCells }) else {
                throw DynamicToolError.invalid("Invalid collection rows.")
            }
        }
        if let metadata {
            guard type == .metadata, metadata.count <= 32, metadata.allSatisfy(\.isValid),
                Set(metadata.map(\.id)).count == metadata.count else { throw invalid }
        }
        if let image {
            guard type == .image, (1...Self.maximumImageBytes).contains(image.count) else { throw invalid }
        }
        if let imageSource {
            guard type == .image, image == nil, imageSource.isValid else { throw invalid }
        }
    }

    private var invalid: DynamicToolError { .invalid("Invalid component: \(id)") }
}
