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
    @StateObject private var drag = NHDrawerDrag()
    @ObservedObject var service: NHDrawerService
    let content: Content
    @State private var editing: NHDrawerTabID?
    @State private var showEditor = false
    @State private var draft = ""
    @State private var problem = ""
    @State private var editorID = UUID()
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
        editorID = UUID()
    }

    private var nameField: some View {
        let token = editorID
        return NHDrawerNameField(
            initial: draft, label: "Group name",
            submit: { value in
                do {
                    if let editing {
                        try service.renameTab(editing, to: value)
                    } else {
                        try service.createTab(title: value)
                    }
                    showEditor = false
                    problem = ""
                    return true
                } catch {
                    problem = error.localizedDescription
                    return false
                }
            }, isCurrent: { showEditor && editorID == token },
            cancel: {
                showEditor = false
                problem = ""
            }
        ).frame(width: 155, height: 23)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(appearance.palette.accent).allowsHitTesting(false))
            .id(token)
    }

    private struct Item: NHNamedTabItem {
        let id: UUID
        let name: String
        let color: NHResourceColor?
        let colorMode: NHTabColorMode?
    }

    private func movable(_ tab: NHDrawerTab) -> some View {
        let tabs = service.state.visibleTabs.filter { $0.placement != .fixed }
        let order = tabs.map { drag.slot(for: $0.id) }
        let colors = NHResourceColor.allCases
        let mode: NHTabColorMode = tab.color == .theme ? .theme : tab.color == .automatic ? .automatic : .manual
        let tint =
            mode == .automatic
            ? colors[(tabs.firstIndex(of: tab) ?? 0) % colors.count] : NHResourceColor(rawValue: tab.color.rawValue)
        let item = Item(
            id: drag.slot(for: tab.id), name: tab.title + (tab.placement == .pinned ? " 📌" : ""), color: tint,
            colorMode: mode)
        let input = NHDrawerPointer(
            item: item, order: order, drag: drag, select: { service.selectTab(tab.id) },
            rename: { edit(tab) }, requestDeletion: { attempt { try service.deleteTab(tab.id) } },
            move: { index in attempt { try service.moveTab(tab.id, to: index) } },
            color: { mode, color in
                let selected: NHDrawerColor =
                    mode == .theme
                    ? .theme
                    : mode == .automatic ? .automatic : NHDrawerColor(rawValue: color?.rawValue ?? "") ?? .automatic
                attempt { try service.setTabColor(tab.id, selected) }
            },
            extraActions: [
                (
                    tab.placement == .pinned ? "Unpin" : "Pin",
                    {
                        attempt { try service.setPinned(tab.id, tab.placement != .pinned) }
                    }
                )
            ], deleteTitle: tab.isGroup ? "Delete Group" : "Remove from tab bar")
        return NHNamedTab(
            input: input, dragState: drag, selected: service.state.selection == tab.id,
            accent: appearance.palette.accent, palette: appearance.palette
        )
        .dropDestination(for: String.self) { values, _ in
            guard tab.isGroup, let token = values.first, let resource = service.droppedResource(token) else {
                return false
            }
            attempt { try service.linkResource(resource, to: tab.id) }
            return problem.isEmpty
        }.id(tab.id)
    }

    private func button(_ tab: NHDrawerTab) -> some View {
        NHDrawerTabButton(
            tab.title + (tab.placement == .pinned ? " 📌" : ""),
            selected: service.state.selection == tab.id, tint: appearance.palette.accent
        ) {
            service.selectTab(tab.id)
        }.id(tab.id)
    }

    public var body: some View {
        VStack(spacing: 0) {
            NHDrawerTabBar(selection: service.state.selection, editing: showEditor ? editorID : nil) {
                ForEach(service.state.visibleTabs) { tab in
                    if tab.placement == .fixed {
                        button(tab)
                    } else if showEditor && editing == tab.id {
                        nameField
                    } else {
                        movable(tab)
                    }
                }
                if showEditor && editing == nil { nameField }
            } add: {
                Button("New Group", systemImage: "plus") { edit(nil) }.labelStyle(.iconOnly).help("New Group")
                Button("Undo", systemImage: "arrow.uturn.backward") { attempt { try service.undo() } }
                    .labelStyle(.iconOnly).disabled(!service.canUndo).help("Undo last tab or group change")
            }.padding(8)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red).textSelection(.enabled).padding(6) }
            Divider()
            content
        }.background(NHMaterialSurface(shape: Rectangle())).tint(appearance.palette.accent)
    }

}
