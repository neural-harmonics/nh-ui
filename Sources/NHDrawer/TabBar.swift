import NHUI
import NHWindows
import SwiftUI

/// Host-provided tab labels retain their native pointer and context-menu behavior.
public struct NHDrawerTabBar<Key: Hashable, Tabs: View, Add: View>: View {
    let selection: Key
    let editing: UUID?
    let tabs: Tabs
    let add: Add

    public init(selection: Key, editing: UUID? = nil, @ViewBuilder tabs: () -> Tabs, @ViewBuilder add: () -> Add) {
        self.selection = selection
        self.editing = editing
        self.tabs = tabs()
        self.add = add()
    }

    public var body: some View {
        HStack(spacing: 3) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 3) { tabs }
                }.scrollIndicators(.hidden)
                    .onChange(of: selection, initial: true) { _, key in reader.scrollTo(key) }
                    .onChange(of: editing) { _, id in if let id { reader.scrollTo(id) } }
            }
            add
        }
    }
}

public struct NHDrawerTabButton: View {
    let title: String
    let selected: Bool
    let tint: Color?
    let perform: () -> Void
    private var appearance = NHAppearanceSettings()

    public init(_ title: String, selected: Bool, tint: Color? = nil, perform: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.tint = tint
        self.perform = perform
    }

    public var body: some View {
        Button(action: perform) {
            Text(title).font(.caption.weight(.medium)).lineLimit(1).frame(maxWidth: 180)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(
                    selected ? (tint ?? appearance.palette.accent).opacity(0.35) : appearance.palette.field,
                    in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

public struct NHDrawerView<Content: View>: View {
    @ObservedObject var service: NHDrawerService
    let content: Content
    @State private var editing: NHDrawerTabID?
    @State private var showEditor = false
    @State private var draft = ""
    @State private var problem = ""
    @FocusState private var focused: Bool
    private var appearance = NHAppearanceSettings()

    public init(service: NHDrawerService, @ViewBuilder content: () -> Content) {
        self.service = service
        self.content = content()
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            try action()
            problem = ""
        } catch { problem = error.localizedDescription }
    }

    private func edit(_ tab: NHDrawerTab?) {
        editing = tab?.id
        draft = tab?.title ?? ""
        problem = ""
        showEditor = true
        focused = true
    }

    private func submit() {
        attempt {
            if let editing { try service.renameTab(editing, to: draft) } else { try service.createTab(title: draft) }
            showEditor = false
        }
    }

    private func color(_ tab: NHDrawerTab) -> Color {
        let colors: [Color] = [.mint, .blue, .purple, .orange, .pink, .yellow, .red, .green]
        if tab.color == .theme || tab.placement == .fixed { return appearance.palette.accent }
        if tab.color == .automatic { return colors[(service.state.tabs.firstIndex(of: tab) ?? 0) % colors.count] }
        guard let preset = NHResourceColor(rawValue: tab.color.rawValue) else { return appearance.palette.accent }
        return Color(nsColor: preset.swatch)
    }

    private func button(_ tab: NHDrawerTab) -> some View {
        NHDrawerTabButton(
            tab.title + (tab.placement == .pinned ? " 📌" : ""),
            selected: service.state.selection == tab.id, tint: color(tab)
        ) {
            service.selectTab(tab.id)
        }.id(tab.id)
    }

    public var body: some View {
        VStack(spacing: 0) {
            NHDrawerTabBar(selection: service.state.selection) {
                ForEach(service.state.visibleTabs) { tab in
                    if tab.placement == .fixed {
                        button(tab)
                    } else {
                        button(tab)
                            .contextMenu {
                                Button(tab.placement == .pinned ? "Unpin" : "Pin") {
                                    attempt { try service.setPinned(tab.id, tab.placement != .pinned) }
                                }
                                Button("Rename…") { edit(tab) }
                                Menu("Color") {
                                    ForEach(NHDrawerColor.allCases, id: \.self) { color in
                                        Button(color.rawValue.capitalized) {
                                            attempt { try service.setTabColor(tab.id, color) }
                                        }
                                    }
                                }
                                Button(tab.isGroup ? "Delete Group" : "Remove from tab bar", role: .destructive) {
                                    attempt { try service.deleteTab(tab.id) }
                                }
                            }
                            .draggable(token(tab))
                            .dropDestination(for: String.self) { values, _ in
                                if tab.isGroup, let token = values.first, let resource = service.droppedResource(token) {
                                    attempt { try service.linkResource(resource, to: tab.id) }
                                    return problem.isEmpty
                                }
                                let tabs = service.state.visibleTabs.filter { $0.placement != .fixed }
                                guard let from = tabs.first(where: { token($0) == values.first }),
                                    let index = tabs.firstIndex(of: tab)
                                else { return false }
                                attempt { try service.moveTab(from.id, to: index) }
                                return problem.isEmpty
                            }
                    }
                }
            } add: {
                Button("New Group", systemImage: "plus") { edit(nil) }.labelStyle(.iconOnly).help("New Group")
                Button("Undo", systemImage: "arrow.uturn.backward") { attempt { try service.undo() } }
                    .labelStyle(.iconOnly).disabled(!service.canUndo)
            }.padding(8)
            if showEditor {
                HStack {
                    TextField("Group name", text: $draft).focused($focused).onSubmit(submit)
                    Button("Cancel") {
                        showEditor = false
                        problem = ""
                    }.keyboardShortcut(.cancelAction)
                    Button("Save", action: submit)
                }.padding(8)
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled).padding(6) }
            Divider()
            content
        }.background(NHMaterialSurface(shape: Rectangle())).tint(appearance.palette.accent)
    }

    private func token(_ tab: NHDrawerTab) -> String {
        switch tab.id {
        case .group(let id): return "group/" + id.uuidString
        case .resource(let id): return id.kind + "/" + id.id.uuidString
        case .fixed(let id): return id
        }
    }
}
