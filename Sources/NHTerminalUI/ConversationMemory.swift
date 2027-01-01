import SwiftUI
import TerminalKit

/// One preview belongs to one execution account, even if the SSH destination changes.
@MainActor @Observable final class ConversationMemory {
    private let transport: ProviderTransport
    private var account: ProviderExecutionHost?
    private var configurations = [UUID: ProviderConfiguration]()
    private(set) var entries = [ProviderSessionInfo]()
    private(set) var loading = false
    private(set) var errorMessage: String?
    var totalBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }

    init(transport: ProviderTransport) {
        self.transport = transport
    }

    func title(for entry: ProviderSessionInfo) -> String {
        let model = entry.model == "system" ? "System" : entry.model
        guard let configuration = configurations[entry.configuration] else {
            return "Removed engine · \(model)"
        }
        guard configuration.revision == entry.revision else {
            return "\(configuration.name) (earlier settings) · \(model)"
        }
        let engine = NHAgentProvider().settings.first { $0.id == configuration.engine }?.name ?? configuration.engine
        let name = configuration.name
        let label = name.hasPrefix(engine) ? name : "\(engine) · \(name)"
        return "\(label) · \(model)"
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let (host, sessions, engines) = try await Task.detached { [transport] in
                let rpc = try ProviderSession(transport: transport)
                return (rpc.installation?.host, try rpc.savedSessions(), try rpc.list())
            }.value
            account = host
            entries = sessions
            configurations = Dictionary(engines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func forget(_ entry: ProviderSessionInfo) async {
        guard !loading, errorMessage == nil, let account, !entry.busy, entries.contains(entry) else { return }
        loading = true
        defer { loading = false }
        do {
            try await Task.detached { [transport] in
                let rpc = try ProviderSession(transport: transport)
                guard rpc.installation?.host == account, rpc.installation?.sessionCleanup == true else {
                    throw ProviderFailure("The execution host changed. Refresh before trying again.")
                }
                try rpc.clearSession(entry)
            }.value
            entries.removeAll { $0.id == entry.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

@MainActor struct ConversationMemoryView: View {
    let host: String
    @State private var memory: ConversationMemory
    @State private var pending: ProviderSessionInfo?

    init(host: String, transport: ProviderTransport) {
        self.host = host
        _memory = State(initialValue: ConversationMemory(transport: transport))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("NHAgent · Conversation memory", systemImage: "bubble.left.and.bubble.right")
                    .font(.headline).fixedSize()
                Spacer()
                Text(host).lineLimit(1).truncationMode(.middle).help("Execution host: \(host)")
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await memory.refresh() } }
                    .labelStyle(.iconOnly).help("Refresh conversation memory").disabled(memory.loading)
            }
            Text("NHAgent remembers previous conversations so you can continue where you left off.")
            Text("Remove memory when you want NHAgent to forget a conversation or free up storage space.")
            if memory.loading && memory.entries.isEmpty {
                ProgressView("Loading conversation memory…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = memory.errorMessage {
                ContentUnavailableView("Refresh conversation memory", systemImage: "exclamationmark.triangle",
                    description: Text(message)).frame(maxHeight: .infinity)
            } else {
                HStack {
                    Text(memory.entries.count == 1 ? "1 conversation" : "\(memory.entries.count) conversations")
                    Spacer()
                    if memory.loading { ProgressView().controlSize(.small) }
                    Text(size(memory.totalBytes))
                }.font(.headline)
                Divider()
                if memory.entries.isEmpty {
                    ContentUnavailableView("No saved memory", systemImage: "bubble.left.and.bubble.right",
                        description: Text("Conversations NHAgent saves on this host will appear here automatically."))
                        .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(memory.entries, id: \.id) { entry in
                                row(entry)
                                Divider()
                            }
                        }.padding(.horizontal, 2)
                    }.disabled(memory.loading)
                }
            }
            Text("Your chat transcripts, terminal history and engine settings will remain available.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(18).frame(width: 494, height: 470)
        .task {
            await memory.refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                if pending == nil && memory.errorMessage == nil { await memory.refresh() }
            }
        }
        .alert("Forget this conversation?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Forget conversation", role: .destructive) { Task { await memory.forget(entry) } }
        } message: { _ in
            Text("NHAgent will permanently forget the saved context for this conversation. You can still read its transcript, but NHAgent will no longer remember it.\n\nThis action cannot be undone.")
        }
    }

    private func row(_ entry: ProviderSessionInfo) -> some View {
        let title = memory.title(for: entry)
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).lineLimit(2).help(title)
                Text("\(entry.modified.formatted(date: .abbreviated, time: .shortened)) · \(size(entry.bytes))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if entry.busy {
                Text("In use").foregroundStyle(.secondary)
            } else {
                Button("Forget…", role: .destructive) { pending = entry }
            }
        }
    }

    private func size(_ bytes: Int64) -> String {
        bytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
