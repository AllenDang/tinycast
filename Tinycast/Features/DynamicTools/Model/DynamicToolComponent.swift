import Foundation

struct DynamicToolRow: Decodable, Equatable, Identifiable, Sendable {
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

struct DynamicToolMetadata: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let value: String

    var isValid: Bool {
        DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(label) && value.utf8.count <= 1024
    }
}

struct DynamicToolOption: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String

    var isValid: Bool { DynamicToolManifest.isIdentifier(id) && DynamicToolManifest.isLabel(label) }
}

struct DynamicToolComponent: Decodable, Equatable, Identifiable, Sendable {
    enum Kind: String, Decodable, Sendable {
        case text, multiline, button, markdown, list, progress
        case label, divider, toggle, picker, stepper, section, row
        case search, password, date, grid, table, metadata, image, spacer
    }

    enum ProgressControlSize: String, Decodable, Sendable { case mini, small, regular, large, extraLarge }

    struct Layout: Decodable, Equatable, Sendable {
        enum Horizontal: String, Decodable, Sendable { case leading, center, trailing }
        enum Vertical: String, Decodable, Sendable { case top, center, bottom, firstTextBaseline, lastTextBaseline }
        enum Distribution: String, Decodable, Sendable { case equal, leading, center, trailing, spaceBetween }
        enum Width: String, Decodable, Sendable { case fit, fill }
        enum Spacing: String, Decodable, Sendable { case none, xs, sm, md, lg, xl, xxl }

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

        func isValid(for type: Kind) -> Bool {
            (type == .row || (verticalAlignment == nil && distribution == nil))
                && (spacing == nil || type == .row || type == .section)
                && (minWidth.map { (0...1600).contains($0) } ?? true)
                && (maxWidth.map { (1...1600).contains($0) && $0 >= (minWidth ?? 0) } ?? true)
                && (minHeight.map { (0...800).contains($0) } ?? true)
        }
    }

    let id: String
    let type: Kind
    var label: String?
    var text: String?
    var rows: [DynamicToolRow]?
    var progress: Double?
    var controlSize: ProgressControlSize?
    var showLabel: Bool?
    var disabled: Bool?
    var value: DynamicToolValue?
    var options: [DynamicToolOption]?
    var min: Int?
    var max: Int?
    var children: [String]?
    var notifyOnChange: Bool?
    var emptyText: String?
    var hasMore: Bool?
    var gridColumns: Int?
    var tableHeaders: [String]?
    var metadata: [DynamicToolMetadata]?
    var image: Data?
    var layout: Layout?

    static let maximumImageBytes = 40 * 1024

    var isTextInput: Bool { type == .text || type == .multiline || type == .search || type == .password }
    var isDiscreteInput: Bool { type == .toggle || type == .picker || type == .stepper || type == .date }
    var isInput: Bool { isTextInput || isDiscreteInput }
    var isCollection: Bool { type == .list || type == .grid || type == .table }
    var isInteractive: Bool { isInput || type == .button || isCollection }
    var isContainer: Bool { type == .section || type == .row }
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
        default: return false
        }
    }

    func validate() throws {
        let needsLabel = isInput || type == .button || type == .label
        let allowsLabel = type != .divider && type != .row && type != .spacer
        let allowsShowLabel = type == .progress || type == .text || type == .multiline
        let validBounds = type == .stepper ? numberRange != nil : min == nil && max == nil
        guard DynamicToolManifest.isIdentifier(id), label.map(DynamicToolManifest.isLabel) ?? true,
            !needsLabel || label != nil, allowsLabel || label == nil,
            rows == nil || isCollection,
            (progress == nil && controlSize == nil) || type == .progress,
            showLabel == nil || allowsShowLabel,
            disabled == nil || isInteractive,
            text == nil || type == .markdown || type == .label,
            (text?.utf8.count ?? 0) <= 256 * 1024,
            progress.map({ (0...1).contains($0) }) ?? true,
            value.map(accepts) ?? true,
            notifyOnChange == nil || isDiscreteInput,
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
        if let children {
            let limit = type == .row ? 4 : 16
            guard isContainer, (1...limit).contains(children.count) else { throw invalid }
        } else if isContainer { throw invalid }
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
    }

    private var invalid: DynamicToolError { .invalid("Invalid component: \(id)") }
}
