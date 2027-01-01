import NHDrawer
import NHUI
import NHWindows
import SwiftUI
import TerminalKit

/// Hosts own runtime identity and saved fractions. The divider only routes changes.
public struct NHTerminalPanes: View {
    let tree: TerminalTree
    let changed: (UUID, Double) -> Void
    let leaf: (UUID) -> AnyView

    public init(
        tree: TerminalTree, changed: @escaping (UUID, Double) -> Void, leaf: @escaping (UUID) -> AnyView
    ) {
        self.tree = tree
        self.changed = changed
        self.leaf = leaf
    }

    public var body: some View { branch(tree) }

    private func branch(_ node: TerminalTree) -> AnyView {
        switch node {
        case .pane(let id): return leaf(id)
        case .split(let id, let vertical, let fraction, let a, let b):
            return AnyView(
                NativeDivision(vertical: vertical, fraction: fraction, first: branch(a), second: branch(b)) {
                    changed(id, $0)
                }.id(id))
        }
    }
}

public struct NHPaneProfileMenu: View {
    @Environment(\.nhDragBarStyle) private var barStyle
    let profiles: [TerminalProfile]
    let current: TerminalProfile
    let explicit: UUID?
    let select: (UUID?) -> Void
    let edit: () -> Void
    let manage: () -> Void

    public init(
        profiles: [TerminalProfile], current: TerminalProfile, explicit: UUID?,
        select: @escaping (UUID?) -> Void, edit: @escaping () -> Void, manage: @escaping () -> Void
    ) {
        self.profiles = profiles
        self.current = current
        self.explicit = explicit
        self.select = select
        self.edit = edit
        self.manage = manage
    }

    public var body: some View {
        Menu {
            ForEach(profiles) { option in choice(option.name, id: option.id) }
            Divider()
            choice("Use terminal default", id: nil)
            Button("Edit current profile…", action: edit)
            Button("Manage profiles…", action: manage)
        } label: {
            if barStyle != nil {
                NHToolbarIcon("paintpalette")
            } else {
                Label(current.name, systemImage: "paintpalette").lineLimit(1)
            }
        }.menuStyle(.borderlessButton).menuIndicator(barStyle == nil ? .automatic : .hidden)
            .accessibilityLabel("Pane profile, " + current.name)
            .help("Change pane profile (currently " + current.name + ")")
    }

    private func choice(_ name: String, id: UUID?) -> some View {
        Button {
            select(id)
        } label: {
            if explicit == id { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }
}

public struct NHPaneSplitMenu<Extra: View>: View {
    let right: Bool
    let profiles: [TerminalProfile]
    let split: (UUID?) -> Void
    let extra: Extra

    public init(
        right: Bool, profiles: [TerminalProfile], split: @escaping (UUID?) -> Void,
        @ViewBuilder extra: () -> Extra
    ) {
        self.right = right
        self.profiles = profiles
        self.split = split
        self.extra = extra()
    }

    public var body: some View {
        Menu(right ? "Split right" : "Split down") {
            Button("Inherit pane profile") { split(nil) }
            Menu("Split with Profile…") {
                ForEach(profiles) { profile in Button(profile.name) { split(profile.id) } }
            }
            extra
        }
    }
}

/// A detached layout has one owner, even when several rows point at its panes.
public struct NHTerminalRowActions: View {
    let id: UUID
    let title: String
    let detached: Bool
    let available: Bool
    let open: () -> Void
    let detach: () -> Void
    let dock: () -> Void

    public init(
        id: UUID, title: String, detached: Bool, available: Bool = true,
        open: @escaping () -> Void, detach: @escaping () -> Void, dock: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.detached = detached
        self.available = available
        self.open = open
        self.detach = detach
        self.dock = dock
    }

    public var body: some View {
        if detached {
            NHDrawerActionButton(.dock, "Dock " + title, id, action: dock)
        } else {
            NHDrawerActionButton(.open, "Open " + title, id, action: open).disabled(!available)
            NHDrawerActionButton(.detach, "Detach " + title, id, action: detach).disabled(!available)
        }
    }
}

public struct NHTerminalRowLabel: View {
    let sessionDetail: String?
    let title: String
    let layout: Bool
    let host: String
    let folder: String
    let tint: Color
    let search: (term: String, accent: Color)?

    public init(
        title: String, layout: Bool, host: String, folder: String, tint: Color,
        search: (term: String, accent: Color)? = nil, sessionDetail: String? = nil
    ) {
        self.sessionDetail = sessionDetail
        self.title = title
        self.layout = layout
        self.host = host
        self.folder = folder
        self.tint = tint
        self.search = search
    }

    public var body: some View {
        let location = nhDrawerLocation(host: host, folder: folder)
        let name = NHResourceName(name: title, detail: sessionDetail ?? (layout ? "Terminal layout" : "Terminal"), search: search)
        HStack(spacing: 8) {
            Image(systemName: layout ? "rectangle.split.2x2" : "terminal.fill")
                .foregroundStyle(tint).frame(width: 28)
                .help(layout ? "Terminal layout" : "Terminal")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                    if sessionDetail == nil { Text("—").font(.callout).frame(width: 166, alignment: .leading) }
                    Text(location).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        .truncationMode(.middle).frame(width: 202, alignment: .leading)
                }.frame(idealWidth: sessionDetail == nil ? 532 : 354)
                HStack(spacing: 6) {
                    name.frame(maxWidth: .infinity, alignment: .leading)
                    Text(location).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }.frame(idealWidth: 224)
                name.frame(maxWidth: .infinity, alignment: .leading)
            }.help([host, folder].filter { !$0.isEmpty }.joined(separator: " · "))
        }.contentShape(Rectangle())
    }
}
