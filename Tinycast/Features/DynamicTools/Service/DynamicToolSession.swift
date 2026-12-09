import Foundation

@MainActor
@Observable
final class DynamicToolSession: Identifiable {
    let id = UUID()
    let tool: DynamicTool
    private(set) var state = DynamicToolViewState()
    private(set) var isConnected = false
    private(set) var notice: String?

    @ObservationIgnored private var transport: DynamicToolProcess?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var searchTasks: [String: Task<Void, Never>] = [:]

    init(tool: DynamicTool) { self.tool = tool }

    func connect(argument: String? = nil) {
        do {
            let hello = try DynamicToolEvent.hello(argument: argument)
            let process = try DynamicToolProcess(tool: tool)
            transport = process
            isConnected = true
            try process.send(hello)
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { self?.disconnect(notice: "The tool did not send its view within five seconds.") }
            }
            reader = Task { [weak self, weak process] in
                guard let messages = process?.messages else { return }
                do {
                    for try await message in messages {
                        guard !Task.isCancelled, let process, self?.transport === process else { return }
                        try self?.state.apply(message)
                        if message.type == .view {
                            self?.cancelSearches()
                            self?.deadline?.cancel()
                            self?.deadline = nil
                        }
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

    func edit(_ value: DynamicToolValue, id: String) {
        guard isConnected, state.edit(value, id: id) else { return }
        if state.component(id: id)?.type == .search {
            searchTasks[id]?.cancel()
            searchTasks[id] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                searchTasks[id] = nil
                if state.inputs[id] == value, let event = state.changeEvent(component: id) { send(event) }
            }
        } else if let event = state.changeEvent(component: id) {
            send(event)
        }
    }

    func send(component id: String, row: String? = nil) {
        if let event = state.activationEvent(component: id, row: row) { send(event) }
    }

    func loadMore(component id: String) {
        if let event = state.loadMoreEvent(component: id) { send(event) }
    }

    private func cancelSearches() {
        searchTasks.values.forEach { $0.cancel() }
        searchTasks.removeAll()
    }

    private func send(_ event: DynamicToolEvent) {
        guard let transport else { return }
        do {
            try transport.send(event)
            notice = nil
        } catch {
            notice = String(error.localizedDescription.prefix(500))
        }
    }

    func close() {
        let process = transport
        resetTransport()
        process?.close()
    }

    func disconnect(notice: String? = nil) {
        let process = transport
        resetTransport()
        process?.terminate()
        self.notice = notice.map { String($0.prefix(500)) }
    }

    private func resetTransport() {
        transport = nil
        cancelSearches()
        reader?.cancel()
        reader = nil
        deadline?.cancel()
        deadline = nil
        isConnected = false
    }
}
