import NHUI
import NHWindows
import SwiftUI
import TerminalKit

/// Each presentation is bound to one authenticated execution host.
public struct NHProviderConnections: View {
    private let provider: String
    private let host: String
    private let local: Bool
    private let transport: ProviderTransport
    private let changed: () -> Void
    @State private var showingEngines = false
    @State private var showingMemory = false

    public init(
        provider: String, host: String, local: Bool, transport: ProviderTransport, changed: @escaping () -> Void = {}
    ) {
        self.provider = provider
        self.host = host
        self.local = local
        self.transport = transport
        self.changed = changed
    }

    public var body: some View {
        HStack {
            Button("Engines…") { showingEngines = true }
                .popover(isPresented: $showingEngines) {
                    ConnectionLibrary(provider: provider, host: host, local: local, transport: transport, changed: changed)
                        .id(host + provider).nhWindowFocus(neutral: true)
                }
            if provider == "NHAgent" {
                Button("Manage memory…") { showingMemory = true }
                    .popover(isPresented: $showingMemory) {
                        ConversationMemoryView(host: host, transport: transport)
                            .id(host).nhWindowFocus(neutral: true)
                    }
            }
        }
    }
}

// SwiftUI can still read or write a field while the editor is being removed.
// Keep those bindings attached to their own edit, even after Save or Cancel.
@Observable final class ProviderConnectionDraft {
    var configuration: ProviderConfiguration

    init(_ configuration: ProviderConfiguration) {
        self.configuration = configuration
    }

    var binding: Binding<ProviderConfiguration> { Bindable(self).configuration }

    func select(_ engine: ProviderSettingsDescriptor, local: Bool) {
        // Credentials and lifecycle settings belong to the old server.
        let previous = configuration
        var next = ProviderConfiguration(id: previous.id, name: previous.name,
            provider: previous.provider, engine: engine.id)
        next.revision = previous.revision
        next.enabled = previous.enabled
        next.local = local || engine.endpoint == nil
        if engine.endpoint == nil {
            next.model = "system"
        } else if next.local, let endpoint = engine.endpoint, let host = URL(string: endpoint)?.host,
                  ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) {
            next.endpoint = endpoint
        }
        configuration = next
    }

    func prepared(for engine: ProviderSettingsDescriptor, existing: [ProviderConfiguration]) -> ProviderConfiguration {
        var result = configuration
        result.name = result.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.endpoint = result.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if engine.endpoint == nil { result.model = "system" }
        guard result.name.isEmpty else { return result }
        var base = engine.name
        if !result.local, let host = URL(string: result.endpoint)?.host {
            base += " · " + String(host.prefix(80))
        }
        result.name = base
        var suffix = 2
        while existing.contains(where: { $0.id != result.id && $0.name.caseInsensitiveCompare(result.name) == .orderedSame }) {
            result.name = base + " " + String(suffix)
            suffix += 1
        }
        return result
    }
}

private struct ConnectionLibrary: View {
    let provider: String
    let host: String
    let local: Bool
    let transport: ProviderTransport
    let changed: () -> Void
    @State private var items = [ProviderConfiguration]()
    @State private var engines = [ProviderSettingsDescriptor]()
    @State private var inventory = [EngineInventory]()
    @State private var draft: ProviderConnectionDraft?
    @State private var advanced = false
    @State private var models = [ProviderModel]()
    @State private var version = ""
    @State private var message = ""
    @State private var busy = false
    @State private var discovering = false
    @State private var removing: ProviderConfiguration?
    @State private var secret = ""

    private struct Snapshot {
        let items: [ProviderConfiguration]
        let engines: [ProviderSettingsDescriptor]
        let inventory: [EngineInventory]
        let version: String
    }

    private var loading: Bool { busy || discovering }

    private func perform<T>(
        discovery: Bool = false, _ operation: @escaping (ProviderSession) throws -> T, then: @escaping (T) -> Void
    ) {
        guard !loading else { return }
        if discovery { discovering = true } else { busy = true }
        message = ""
        let transport = transport
        Task {
            defer { if discovery { discovering = false } else { busy = false } }
            do {
                let result = try await Task.detached { try operation(ProviderSession(transport: transport)) }.value
                then(result)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func refresh() {
        perform(discovery: true) { rpc in
            try Snapshot(
                items: rpc.list(), engines: rpc.request("settings/list"),
                inventory: rpc.request("engine/discover", timeout: 310), version: rpc.installation?.version ?? "")
        } then: { snapshot in
            items = snapshot.items
            engines = snapshot.engines
            inventory = snapshot.inventory
            version = snapshot.version
        }
    }

    private func edit(_ value: ProviderConfiguration?) {
        advanced = false
        secret = ""
        message = ""
        models = inventory.first { $0.id == value?.id }?.models ?? []
        draft = value.map(ProviderConnectionDraft.init)
    }

    private func save(_ value: ProviderConfiguration) {
        let password = secret
        perform { rpc in
            if value.authentication == "keychain", !password.isEmpty {
                let _: Bool = try rpc.request(
                    "credential/add", ["configuration": try ProviderJSON.object(value), "value": password])
            }
            return try rpc.save(value)
        } then: { saved in
            items.removeAll { $0.id == saved.id }
            items.append(saved)
            edit(nil)
            changed()
            Task { refresh() }
        }
    }

    private func test(_ value: ProviderConfiguration, inference: Bool) {
        perform { rpc -> [ProviderModel] in
            let params = ["configuration": try ProviderJSON.object(value)]
            if inference {
                struct Reply: Decodable { let output: String }
                let _: Reply = try rpc.request("inference/test", params, timeout: 310)
                return []
            }
            return try rpc.request("engine/test", params, timeout: 310)
        } then: { values in
            if !inference { models = values }
            message = inference ? "Inference succeeded" : "Connected · \(values.count) models"
        }
    }

    private var panelHeight: CGFloat {
        if advanced { return 470 }
        let feedback: CGFloat = message.isEmpty ? 0 : 54
        if draft != nil { return 298 + feedback }
        let rows = CGFloat(max(1, items.count) + available.count)
        return min(470, 112 + rows * 60 + (available.isEmpty ? 0 : 42) + feedback)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(provider, systemImage: "cpu").font(.headline)
                Text(version).foregroundStyle(.secondary)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Text(host).lineLimit(1).help("Execution host")
            }
            if let draft {
                editor(draft).id(ObjectIdentifier(draft)).disabled(busy)
            } else {
                ScrollView { library }.disabled(loading)
            }
            if !message.isEmpty { Text(message).font(.callout).textSelection(.enabled) }
        }.padding(18).frame(width: 494, height: panelHeight).interactiveDismissDisabled(draft != nil || busy)
            .task {
                refresh()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    if draft == nil && !loading && removing == nil { refresh() }
                }
            }
            .alert(
                "Remove this connection?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
            ) {
                Button("Remove", role: .destructive) {
                    if let value = removing {
                        perform {
                            try $0.remove(value)
                        } then: {
                            items.removeAll { $0.id == value.id }
                            changed()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    private var available: [EngineInventory] {
        inventory.filter { info in
            let engine = info.configuration
            return engine.revision == 0 && info.status == "running" && !items.contains {
                $0.local && $0.engine == engine.engine && $0.endpoint == engine.endpoint
            }
        }
    }

    private func addEngine() {
        guard let first = engines.first(where: { engine in
            engine.endpoint != nil || available.contains { $0.configuration.engine == engine.id }
        }) ?? engines.first else { return }
        let draft = ProviderConnectionDraft(.init(name: "", provider: provider, engine: first.id))
        draft.select(first, local: true)
        edit(draft.configuration)
    }

    private func engineIcon(local: Bool) -> some View {
        Image(systemName: local ? "cpu" : "network")
            .font(.title3).foregroundStyle(.secondary).frame(width: 28)
    }

    private func subtitle(_ value: ProviderConfiguration, engine: String, info: EngineInventory?) -> String {
        var details = [value.local ? "Local" : "Remote"]
        if value.name != engine && !value.name.hasPrefix(engine + " · ") { details.append(engine) }
        if !value.local, let host = URL(string: value.endpoint)?.host, !value.name.contains(host) {
            details.append(host)
        }
        if details.count == 1, let count = info?.models.count, count > 0 {
            details.append(count == 1 ? "1 model" : "\(count) models")
        }
        return details.joined(separator: " · ")
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Connected engines").font(.headline)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { refresh() }
                    .labelStyle(.iconOnly).help("Refresh engines")
                Button("Add engine…", systemImage: "plus") { addEngine() }
                    .disabled(engines.isEmpty)
            }
            if items.isEmpty && !loading {
                Text("Connect a local engine or add a remote server.").foregroundStyle(.secondary)
            }
            ForEach(items) { value in
                let info = inventory.first { $0.id == value.id && $0.configuration.revision == value.revision }
                let engine = engines.first { $0.id == value.engine }
                HStack(spacing: 10) {
                    engineIcon(local: value.local)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(value.name).font(.headline).lineLimit(1)
                        Text(subtitle(value, engine: engine?.name ?? value.engine, info: info))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }.help(value.endpoint.isEmpty ? value.name : value.endpoint)
                    Spacer()
                    let ready = info?.status == "running" && value.enabled
                    Text(value.enabled ? (ready ? "Ready" : info?.status.capitalized ?? "Checking") : "Disabled")
                        .font(.callout).foregroundStyle(ready ? Color.green : Color.secondary)
                    Button("Edit") { edit(value) }
                    Menu {
                        Button("Duplicate") { edit(value.duplicate()) }
                        Button(value.enabled ? "Disable" : "Enable") {
                            var copy = value
                            copy.enabled.toggle()
                            save(copy)
                        }
                        if value.local, let engine = engines.first(where: { $0.id == value.engine }), engine.managed {
                            ForEach(info?.managed == true ? ["stop", "restart"] : ["start"], id: \.self) { action in
                                Button(action.capitalized) { lifecycle(action, value) }
                            }
                            if engine.unload && !value.model.isEmpty {
                                Button("Unload preferred model") { lifecycle("unload", value) }
                            }
                        }
                        Button("Remove…", role: .destructive) { removing = value }
                    } label: {
                        Image(systemName: "ellipsis")
                    }.fixedSize()
                }
                Divider()
            }
            if !available.isEmpty {
                Text(local ? "Available on this Mac" : "Available on " + host).font(.headline)
                ForEach(available) { info in
                    HStack(spacing: 10) {
                        engineIcon(local: true)
                        Text(info.configuration.name)
                        Spacer()
                        Button("Connect") {
                            let engine = info.configuration
                            guard let descriptor = engines.first(where: { $0.id == engine.engine }) else { return }
                            let draft = ProviderConnectionDraft(.init(name: "", provider: provider, engine: engine.engine))
                            draft.select(descriptor, local: true)
                            save(draft.prepared(for: descriptor, existing: items))
                        }
                    }
                }
            }
        }.padding(.horizontal, 2)
    }

    private func lifecycle(_ action: String, _ value: ProviderConfiguration) {
        perform { rpc -> Bool in
            try rpc.request("engine/" + action, ["configuration": try ProviderJSON.object(value)])
        } then: { _ in
            changed()
            Task { refresh() }
        }
    }

    @ViewBuilder private func editor(_ draft: ProviderConnectionDraft) -> some View {
        let c = draft.binding
        let value = draft.configuration
        let choices = engines.filter { value.local || $0.endpoint != nil }
        let descriptor = choices.first { $0.id == value.engine }
        let needsAddress = !value.local || (descriptor?.endpoint != nil && descriptor?.managed == false)
        let prepared = descriptor.map { draft.prepared(for: $0, existing: items) }
        let incomplete = descriptor == nil || (needsAddress && prepared?.endpoint.isEmpty != false)
        VStack(alignment: .leading, spacing: 14) {
            Text(value.revision == 0 ? "Add engine" : "Edit engine").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Location", selection: Binding(get: { value.local }, set: { location in
                        guard location != value.local, let engine = engines.first(where: {
                            $0.id == value.engine && (location || $0.endpoint != nil)
                        }) ?? engines.first(where: { $0.endpoint != nil }) else { return }
                        select(engine, local: location, draft: draft)
                    })) {
                        Text("Local").tag(true)
                        Text("Remote").tag(false)
                    }.pickerStyle(.segmented).frame(maxWidth: .infinity, alignment: .leading)
                    Picker("Engine", selection: Binding(get: { value.engine }, set: { id in
                        guard let engine = choices.first(where: { $0.id == id }), id != value.engine else { return }
                        select(engine, local: value.local, draft: draft)
                    })) {
                        ForEach(choices) { Text($0.name).tag($0.id) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if needsAddress {
                        addressField(c)
                    } else if descriptor?.endpoint == nil {
                        Label(local ? "Uses the system model on this Mac." : "Uses the system model on \(host).", systemImage: "cpu")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Label(value.endpoint, systemImage: "network")
                            .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Divider()
                    DisclosureGroup("Advanced", isExpanded: $advanced) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("Name", text: c.name, prompt: Text(prepared?.name ?? "Engine name"))
                            if descriptor?.endpoint != nil {
                                if !needsAddress { addressField(c) }
                                advancedSettings(c, descriptor: descriptor)
                            }
                            if let prepared {
                                Button("Test Inference") { test(prepared, inference: true) }
                                    .disabled(incomplete || prepared.model.isEmpty || !secret.isEmpty)
                            }
                            if value.revision > 0 { Button("Save as copy…") { edit(value.duplicate()) } }
                        }.padding(.top, 8)
                    }
                }.padding(3)
            }
            Divider()
            HStack {
                Button("Test Connection") {
                    if let prepared { test(prepared, inference: false) }
                }.disabled(incomplete || !secret.isEmpty)
                Spacer()
                Button("Cancel") { edit(nil) }
                Button(value.revision == 0 ? "Connect" : "Save") {
                    if let prepared { save(prepared) }
                }.buttonStyle(.borderedProminent).disabled(incomplete)
            }
        }
    }

    private func select(_ engine: ProviderSettingsDescriptor, local: Bool, draft: ProviderConnectionDraft) {
        secret = ""
        models = []
        message = ""
        draft.select(engine, local: local)
    }

    private func addressField(_ c: Binding<ProviderConfiguration>) -> some View {
        let prompt = c.local.wrappedValue ? "http://127.0.0.1:8080/v1" : "https://server.example.com"
        return TextField("Server address", text: c.endpoint, prompt: Text(prompt))
            .onChange(of: c.endpoint.wrappedValue) { _, _ in models = [] }
    }

    @ViewBuilder private func advancedSettings(
        _ c: Binding<ProviderConfiguration>, descriptor: ProviderSettingsDescriptor?
    ) -> some View {
        let value = c.wrappedValue
        Picker("Authentication", selection: c.authentication) {
            Text("None").tag("none")
            if local { Text("Keychain").tag("keychain") }
            Text("Environment reference").tag("environment")
        }.onChange(of: value.authentication) { _, _ in
            secret = ""
            c.credentialReference.wrappedValue = ""
        }
        if value.authentication != "none" {
            TextField("Credential reference", text: c.credentialReference)
            if local && value.authentication == "keychain" {
                SecureField("New Keychain item · leave blank to reuse", text: $secret)
            }
        }
        HStack {
            TextField("Preferred model", text: c.model)
            Menu("Models") {
                ForEach(models) { m in
                    Button(m.id + (m.loaded == true ? " · Loaded" : "")) { c.model.wrappedValue = m.id }
                }
            }.fixedSize().disabled(models.isEmpty)
        }
        Toggle("Automatically discover models", isOn: c.discover)
        Stepper("Connection timeout · \(value.timeout)s", value: c.timeout, in: 1...300)
        if value.local && descriptor?.managed == true {
            Toggle("Start engine when needed", isOn: c.startOnDemand)
            Stepper(
                value.idleSeconds == 0 ? "Keep running" : "Stop after \(value.idleSeconds)s idle",
                value: c.idleSeconds, in: 0...86400, step: 60)
        }
        if !secret.isEmpty { Text("Save the new Keychain item before testing.").font(.caption) }
    }
}
