import NHWindows
import NHUI
import SwiftUI
import TerminalKit

private func setupMenuLabel<Content: View>(compact: Bool = false, @ViewBuilder content: () -> Content) -> some View {
    HStack(spacing: 8) {
        content().lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 8)
        Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
    }
    .modifier(NHSetupField(compact: compact))
    .contentShape(Rectangle())
}

public struct NHModelPicker: View {
    private let selection: Binding<String>
    private let models: [ModelOption]?
    private let error: String?
    private let available: Bool
    private let compact: Bool
    private let refresh: () -> Void
    @State private var browsing = false
    @State private var query = ""

    public init(
        selection: Binding<String>, models: [ModelOption]?, error: String?, available: Bool,
        compact: Bool = false, refresh: @escaping () -> Void
    ) {
        self.selection = selection
        self.models = models
        self.error = error
        self.available = available
        self.compact = compact
        self.refresh = refresh
    }

    public var body: some View {
        let options = models ?? []
        let selected = selection.wrappedValue
        let label = options.first { $0.id == selected }?.name ?? (selected.isEmpty ? "Provider default" : selected)
        Button {
            query = ""
            browsing = true
        } label: {
            setupMenuLabel(compact: compact) { Text(label) }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $browsing) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Search models", text: $query)
                let automatic = ModelOption(id: "", name: "Provider default", efforts: [], isDefault: false)
                let saved =
                    !selected.isEmpty && !options.contains(where: { $0.id == selected })
                    ? [ModelOption(id: selected, name: selected + " · Saved", efforts: [], isDefault: false)] : []
                let rows = ([automatic] + options.filter { !$0.id.isEmpty } + saved).filter {
                    query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                        || $0.id.localizedCaseInsensitiveContains(query)
                }
                List {
                    ForEach(rows) { row in
                        Button {
                            selection.wrappedValue = row.id
                            browsing = false
                        } label: {
                            HStack {
                                Image(systemName: selected == row.id ? "checkmark.circle.fill" : "circle")
                                Text(row.name)
                                if row.isDefault { Text("default").foregroundStyle(.secondary) }
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.listStyle(.plain)
                if let error = error {
                    Text(error).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                } else if !available {
                    Text("CLI unavailable").foregroundStyle(.secondary)
                } else if models == nil {
                    ProgressView().controlSize(.small)
                } else if rows.isEmpty {
                    Text("No matching models").foregroundStyle(.secondary)
                }
                Button("Refresh models") { refresh() }
            }.nhWindowFocus(neutral: true).padding(14).frame(width: 340, height: 300)
        }
        .accessibilityLabel("Model").accessibilityValue(label)
    }
}

public struct NHThinkingPicker: View {
    private let options: [ModelOption]?
    private let modelID: String
    @Binding private var effort: String?
    private let compact: Bool

    public init(models: [ModelOption]?, modelID: String, effort: Binding<String?>, compact: Bool = false) {
        self.options = models
        self.modelID = modelID
        _effort = effort
        self.compact = compact
    }
    private var levels: [String] {
        options?.first { modelID.isEmpty ? $0.isDefault : $0.id == modelID }?.efforts ?? []
    }

    public var body: some View {
        Menu {
            Picker("Thinking", selection: $effort) {
                Text("Provider default").tag(String?.none)
                ForEach(levels, id: \.self) { Text($0.capitalized).tag(Optional($0)) }
                if let effort, !levels.contains(effort) { Text(effort.capitalized + " · Saved").tag(Optional(effort)) }
            }.labelsHidden().pickerStyle(.inline)
        } label: {
            setupMenuLabel(compact: compact) { Text(effort?.capitalized ?? "Provider default") }
        }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
            .disabled(levels.isEmpty && effort == nil)
            .accessibilityLabel("Thinking")
    }
}

public struct NHTerminalAgentOptions: View {
    @ObservedObject private var agent: TerminalAgent
    private let models: [ModelOption]?
    private let error: String?
    private let available: Bool
    private let refresh: () -> Void

    public init(
        agent: TerminalAgent, models: [ModelOption]?, error: String?, available: Bool,
        refresh: @escaping () -> Void
    ) {
        self.agent = agent
        self.models = models
        self.error = error
        self.available = available
        self.refresh = refresh
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NHProviderPicker(agent: agent)
            NHModelPicker(
                selection: $agent.modelID, models: models, error: error, available: available,
                compact: true, refresh: refresh
            )
            .help("Choose model for " + agent.provider)
            .onChange(of: agent.modelID) { _, _ in agent.effort = nil }
            NHThinkingPicker(models: models, modelID: agent.modelID, effort: $agent.effort, compact: true)
            if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
            Text("Switching providers clears this conversation and its permissions.").font(.caption).foregroundStyle(
                .secondary)
        }.padding().frame(width: 340)
    }
}
