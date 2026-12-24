import CoreGraphics
import Foundation

@MainActor
@Observable
final class DynamicToolSession: Identifiable {
    let id = UUID()
    let tool: DynamicTool
    @ObservationIgnored private(set) var state = DynamicToolViewState()
    let render = DynamicToolRenderState()
    private(set) var isConnected = false
    private(set) var notice: String?
    private(set) var mask: DynamicToolMaskSession?
    private var dialogMask: DynamicToolMaskSession?
    @ObservationIgnored private var appliedDialogMasks: [(id: String, source: DynamicToolMaskSource, history: DynamicToolMaskHistory)] = []
    private var dismissedDialogID: String?
    private var isApplyingDialogMask = false
    private(set) var isWritingMask = false
    @ObservationIgnored private var isLoadingMask = false
    @ObservationIgnored private var maskFiles: DynamicToolMaskFiles?
    private let imageFileLoader = DynamicToolImageFileLoader()
    @ObservationIgnored private var selectedImages: [String: DynamicToolMaskFiles.FileIdentity] = [:]

    @ObservationIgnored private var transport: DynamicToolProcess?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var changeTasks: [String: Task<Void, Never>] = [:]
    private struct DialogApplyOwner {
        let dialogID: String
        let button: String
        let maskID: String
        let source: DynamicToolMaskSource
    }

    @ObservationIgnored private var dialogApply: (owner: DialogApplyOwner, task: Task<Void, Never>)?

    init(tool: DynamicTool) { self.tool = tool }

    func connect(argument: String? = nil, opening: DynamicToolOpenTrace? = nil) {
        do {
            maskFiles = try? DynamicToolMaskFiles()
            let hello = try DynamicToolEvent.hello(argument: argument, imageMaskSourceDirectory: maskFiles?.sources.path)
            let process = try DynamicToolProcess(tool: tool, opening: opening)
            transport = process
            isConnected = true
            try process.send(hello, helloTrace: opening)
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { self?.disconnect(notice: "The tool did not send its snapshot within five seconds.") }
            }
            reader = Task { [weak self, weak process] in
                guard let messages = process?.messages else { return }
                do {
                    for try await message in messages {
                        guard !Task.isCancelled, let process, self?.transport === process else { return }
                        try self?.receive(message, opening: opening)
                    }
                    if let process, self?.transport === process { self?.disconnect(notice: "The tool exited.") }
                } catch {
                    if let process, self?.transport === process { self?.disconnect(notice: error.localizedDescription) }
                }
            }
        } catch {
            disconnect(notice: error.localizedDescription)
        }
    }

    func receive(_ message: DynamicToolMessage, opening: DynamicToolOpenTrace? = nil) throws {
        let previousDialogID = state.dialog?.id
        let transaction: String? = switch message {
        case .transaction(let id, _, _, _), .malformedTransaction(let id, _): id
        case .snapshot: nil
        }
        let files = maskFiles
        let approved = selectedImages
        do {
            try state.apply(message) { files?.permitsSource($0, selected: approved[$0]) == true }
        } catch {
            guard let transaction else { throw error }
            try transport?.send(.init(type: .rejected, revision: state.revision ?? 0,
                structureRevision: state.structureRevision ?? 0, transaction: transaction,
                reason: String(error.localizedDescription.prefix(500))))
            return
        }
        dialogDidUpdate(previousID: previousDialogID)
        prepareMask()
        render.publish(state)
        if let opening, case .snapshot = message { opening.mark("Open.SnapshotPublished") }
        deadline?.cancel()
        deadline = nil
        try transport?.send(.init(type: .committed, revision: state.revision,
            structureRevision: state.structureRevision, transaction: transaction))
    }

    func takeInitialFocus(for id: String) -> Bool {
        isConnected && state.takeInitialFocus(for: id)
    }

    func edit(_ value: DynamicToolValue, id: String) {
        guard canInteract(id), let component = state.component(id: id), state.edit(value, id: id) else { return }
        let node = render.node(id)
        node?.publishValue(value)
        if component.debouncesChanges {
            changeTasks[id]?.cancel()
            changeTasks[id] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                changeTasks[id] = nil
                if let node, render.node(id) === node, state.component(id: id)?.type == component.type,
                    canInteract(id), state.inputs[id] == value,
                    let event = state.changeEvent(component: id) { send(event) }
            }
        } else if let event = state.changeEvent(component: id) {
            send(event)
        }
    }

    func pickFiles(_ paths: [String], id: String, revision: Int) throws {
        guard canInteract(id), state.revision == revision, let component = state.component(id: id),
            let selection = component.selection, component.disabled != true else { return }
        let value: DynamicToolValue = selection == .images ? .paths(paths) : .text(paths.first ?? "")
        guard paths.count <= (selection == .images ? DynamicToolFileSelection.maximumCount : 1),
            selection.accepts(value) else {
            throw DynamicToolError.invalid("Choose at most \(selection == .images ? "8 images" : "one item") with shorter paths.")
        }
        if selection != .folder {
            let images = try paths.map { path in
                guard let identity = DynamicToolMaskFiles.FileIdentity(path: path) else {
                    throw DynamicToolError.invalid("Choose regular image files.")
                }
                return DynamicToolImageDropScanner.File(path: path, identity: identity)
            }
            try approveImages(images)
        }
        edit(value, id: id)
    }

    func loadImage(_ source: DynamicToolImageSource, componentID: String, pixels: Int) async throws -> CGImage {
        guard isConnected, let files = maskFiles, state.component(id: componentID)?.imageSource == source else {
            throw DynamicToolError.invalid("The image source is no longer available.")
        }
        return try await imageFileLoader.load(source, pixels: pixels, files: files, selected: selectedImages[source.path])
    }

    func receiveImageFiles(_ urls: [URL], id: String, revision: Int) async throws {
        let result = await Task.detached(priority: .userInitiated) {
            Result { try DynamicToolImageDropScanner.files(from: urls) }
        }.value
        guard !Task.isCancelled, canSendActions, canInteract(id), state.revision == revision,
            state.component(id: id)?.dropTarget != nil else { return }
        let images = try result.get()
        guard let event = state.imageFilesEvent(paths: images.map(\.path), component: id, revision: revision) else { return }
        try approveImages(images)
        send(event)
    }

    func componentDrag(expected: DynamicToolComponent) -> DynamicToolComponentDrag? {
        guard canSendActions, canInteract(expected.id), let current = state.component(id: expected.id),
            current.image == expected.image, current.imageSource == expected.imageSource else { return nil }
        return state.componentDrag(source: expected.id, sessionID: id)
    }

    func receiveComponentDrop(_ drag: DynamicToolComponentDrag, target: String) -> Bool {
        guard canSendActions, canInteract(target), canInteract(drag.source),
            let event = state.componentDropEvent(drag, target: target, sessionID: id) else { return false }
        send(event)
        return true
    }

    private func approveImages(_ images: [DynamicToolImageDropScanner.File]) throws {
        var approved = selectedImages
        for file in images { approved[file.path] = file.identity }
        guard approved.count <= 256 else {
            throw DynamicToolError.invalid("This session has reached its file selection limit.")
        }
        selectedImages = approved
    }

    var presentedDialog: DynamicToolDialog? {
        guard isConnected, let dialog = render.dialog, dialog.id != dismissedDialogID else { return nil }
        return dialog
    }

    func dismissDialog(id: String) {
        guard presentedDialog?.id == id, let event = state.dialogDismissalEvent(id: id) else { return }
        dismissedDialogID = id
        dialogMask = nil
        cancelDialogApply()
        cancelChanges()
        send(event)
        loadMaskIfNeeded()
    }

    private func dialogDidUpdate(previousID: String?) {
        if state.dialog?.id != previousID {
            dismissedDialogID = nil
            dialogMask = nil
            cancelDialogApply()
        } else if let apply = dialogApply, !ownsDialogApply(apply.owner) {
            cancelDialogApply()
            dialogMask = nil
        }
    }

    private func ownsDialogApply(_ owner: DialogApplyOwner) -> Bool {
        guard let dialog = state.dialog, dialog.id != dismissedDialogID, dialog.id == owner.dialogID,
            dialog.apply == owner.button,
            state.dialogComponentIDs.contains(owner.button), state.dialogComponentIDs.contains(owner.maskID),
            let button = state.component(id: owner.button), button.type == .button, button.disabled != true,
            let canvas = state.component(id: owner.maskID), canvas.type == .imageMask, canvas.maskSource == owner.source
        else { return false }
        return true
    }

    private func canInteract(_ component: String) -> Bool {
        isConnected && state.dialogComponentIDs.contains(component) == (presentedDialog != nil)
    }

    func maskEditor(id: String) -> DynamicToolMaskSession? {
        let editor = state.dialogComponentIDs.contains(id) ? dialogMask : mask
        return editor?.id == id ? editor : nil
    }

    private var activeMask: DynamicToolMaskSession? {
        guard let component = state.components.first(where: { $0.type == .imageMask }) else { return nil }
        return maskEditor(id: component.id)
    }

    private func prepareMask() {
        guard let component = state.components.first(where: { $0.type == .imageMask }),
            let source = component.maskSource else {
            dialogMask = nil
            return
        }
        if state.dialogComponentIDs.contains(component.id) {
            guard state.dialog?.id != dismissedDialogID else { return }
            if dialogMask?.id != component.id || dialogMask?.source != source {
                let saved = appliedDialogMasks.last { $0.id == component.id && $0.source == source }
                let editor = DynamicToolMaskSession(id: component.id, source: source)
                if let saved { editor.updateDraft(saved.history) }
                dialogMask = editor
            }
        } else {
            dialogMask = nil
            if mask?.id != component.id || mask?.source != source {
                mask = DynamicToolMaskSession(id: component.id, source: source)
            }
        }
        loadMaskIfNeeded()
    }

    private func loadMaskIfNeeded() {
        guard isConnected, !isLoadingMask, let mask = activeMask, mask.isLoading else { return }
        guard let files = maskFiles else {
            mask.load(.failure(DynamicToolError.invalid("Temporary mask storage is unavailable.")))
            return
        }
        isLoadingMask = true
        let source = mask.source
        let selected = source.path.flatMap { selectedImages[$0] }
        Task { [weak self, weak mask] in
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let bytes = if let path = source.path {
                        try files.readSource(path, selected: selected)
                    } else {
                        source.image ?? Data()
                    }
                    return try DynamicToolMaskImage.decode(bytes)
                }
            }.value
            guard let self else { return }
            isLoadingMask = false
            if let mask, self.mask === mask || self.dialogMask === mask { mask.load(result) }
            loadMaskIfNeeded()
        }
    }

    func editMask(_ edit: DynamicToolMaskHistory.Edit, editor: DynamicToolMaskSession) {
        guard canInteract(editor.id), !isWritingMask, !isApplyingDialogMask, maskEditor(id: editor.id) === editor,
            let component = state.component(id: editor.id), component.type == .imageMask,
            component.disabled != true else { return }
        var candidate = editor.history
        guard candidate.apply(edit) else { return }
        if dialogMask === editor {
            editor.updateDraft(candidate)
            return
        }
        guard let files = maskFiles, let image = editor.image else { return }
        if candidate.strokes.isEmpty {
            finishMask(.success(""), history: candidate, editor: editor)
            return
        }
        let (width, height) = (image.width, image.height)
        isWritingMask = true
        editor.pendingHistory = candidate
        Task { [weak self, weak editor, history = candidate] in
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    guard let png = try DynamicToolMaskImage.png(width: width, height: height, history: history)
                    else { return "" }
                    return try files.publish(png)
                }
            }.value
            guard let self else { return }
            isWritingMask = false
            if let editor, mask === editor { finishMask(result, history: history, editor: editor) }
        }
    }

    private func finishMask(
        _ result: Result<String, Error>, history: DynamicToolMaskHistory, editor: DynamicToolMaskSession
    ) {
        guard let path = editor.finish(result, history: history),
            state.recordMask(path, id: editor.id, source: editor.source) else { return }
        render.node(editor.id)?.publishValue(state.inputs[editor.id])
        if let event = state.changeEvent(component: editor.id) { send(event) }
    }

    var canSendActions: Bool {
        isConnected && !isApplyingDialogMask && activeMask?.pendingHistory == nil
    }

    var canEditMask: Bool { !isWritingMask && !isApplyingDialogMask }

    func canActivateButton(id: String) -> Bool {
        guard canSendActions, canInteract(id) else { return false }
        if presentedDialog?.apply == id, let editor = activeMask, dialogMask === editor {
            return editor.image != nil
        }
        return true
    }

    func send(component id: String, row: String? = nil) {
        guard canSendActions, canInteract(id), let event = state.activationEvent(component: id, row: row) else { return }
        if let dialog = presentedDialog, dialog.apply == id, let editor = activeMask, dialogMask === editor {
            applyDialogMask(editor, dialogID: dialog.id, button: id)
        } else {
            send(event)
        }
    }

    func send(accessory id: String, expected image: DynamicToolComponent) {
        guard canSendActions, canInteract(image.id), let revision = state.revision,
            let current = state.component(id: image.id), current.image == image.image, current.imageSource == image.imageSource,
            let event = state.accessoryActivationEvent(id, imageID: image.id, revision: revision) else { return }
        send(event)
    }

    func loadMore(component id: String) {
        guard canSendActions, canInteract(id) else { return }
        if let event = state.loadMoreEvent(component: id) { send(event) }
    }

    private func applyDialogMask(_ editor: DynamicToolMaskSession, dialogID: String, button: String) {
        guard let image = editor.image, let files = maskFiles else { return }
        let owner = DialogApplyOwner(dialogID: dialogID, button: button, maskID: editor.id, source: editor.source)
        let (width, height, history) = (image.width, image.height, editor.history)
        isApplyingDialogMask = true
        let task = Task { [weak self, weak editor] in
            let export = Task.detached(priority: .userInitiated) {
                Result {
                    try Task.checkCancellation()
                    guard let png = try DynamicToolMaskImage.png(width: width, height: height, history: history) else { return "" }
                    try Task.checkCancellation()
                    return try files.publish(png)
                }
            }
            let result = await withTaskCancellationHandler { await export.value } onCancel: { export.cancel() }
            guard let self, !Task.isCancelled else { return }
            isApplyingDialogMask = false
            dialogApply = nil
            guard let editor, dialogMask === editor, ownsDialogApply(owner),
                var event = state.activationEvent(component: button) else {
                dialogMask = nil
                prepareMask()
                return
            }
            if let path = editor.finish(result, history: history) {
                event.values?[editor.id] = .text(path)
                if send(event) { rememberDialogMask(editor, history: history) }
            }
        }
        dialogApply = (owner, task)
    }

    private func rememberDialogMask(_ editor: DynamicToolMaskSession, history: DynamicToolMaskHistory) {
        appliedDialogMasks.removeAll { $0.id == editor.id && $0.source == editor.source }
        appliedDialogMasks.append((editor.id, editor.source, history))
        if appliedDialogMasks.count > 16 { appliedDialogMasks.removeFirst() }
    }

    private func cancelDialogApply() {
        dialogApply?.task.cancel()
        dialogApply = nil
        isApplyingDialogMask = false
    }

    private func cancelChanges() {
        changeTasks.values.forEach { $0.cancel() }
        changeTasks.removeAll()
    }

    @discardableResult
    private func send(_ event: DynamicToolEvent) -> Bool {
        guard let transport else { return false }
        var event = event
        if presentedDialog == nil, !state.dialogComponentIDs.isEmpty {
            event.values = event.values?.filter { !state.dialogComponentIDs.contains($0.key) }
        }
        do {
            try transport.send(event)
            notice = nil
            return true
        } catch {
            notice = String(error.localizedDescription.prefix(500))
            return false
        }
    }

    func close() {
        let process = transport
        let files = maskFiles
        resetTransport()
        if let process { process.close { files?.cleanUp() } } else { files?.cleanUp() }
    }

    func disconnect(notice: String? = nil) {
        let process = transport
        let files = maskFiles
        resetTransport()
        process?.terminate()
        files?.cleanUp()
        self.notice = notice.map { String($0.prefix(500)) }
    }

    private func resetTransport() {
        transport = nil
        cancelChanges()
        reader?.cancel()
        reader = nil
        deadline?.cancel()
        deadline = nil
        isConnected = false
        mask = nil
        dialogMask = nil
        appliedDialogMasks.removeAll()
        dismissedDialogID = nil
        cancelDialogApply()
        maskFiles = nil
        selectedImages.removeAll()
    }
}
