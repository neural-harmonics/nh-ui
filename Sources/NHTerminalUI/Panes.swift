import SwiftUI
import TerminalKit

/// Hosts own runtime identity and saved fractions. The divider only routes changes.
public struct NHTerminalPanes: View {
    let tree: TerminalTree
    let changed: (UUID, Double) -> Void
    let leaf: (UUID) -> AnyView

    public init(tree: TerminalTree, changed: @escaping (UUID, Double) -> Void, leaf: @escaping (UUID) -> AnyView) {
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
            Label(current.name, systemImage: "paintpalette").lineLimit(1)
        }.accessibilityLabel("Pane profile, " + current.name)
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
