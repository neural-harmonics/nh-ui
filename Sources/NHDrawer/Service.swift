import NHDrawerModel
import SwiftUI

@MainActor public protocol NHDrawerHost {
    var fixedTabs: [NHDrawerTab] { get }
    var resources: [NHDrawerResourceID: String] { get }
    func content(for state: NHDrawerState) -> AnyView
}

@MainActor public final class NHDrawerService: ObservableObject {
    @Published public private(set) var state: NHDrawerState
    private let store: any NHDrawerStore
    private var revision: UUID?
    private let dragScope = UUID().uuidString
    private var catalog: Set<NHDrawerResourceID>?
    private var previous: NHDrawerState?
    public var canUndo: Bool { previous != nil }

    public init(fixed: [NHDrawerTab], store: any NHDrawerStore) throws {
        let saved = try store.load()
        guard fixed.allSatisfy({ $0.placement == .fixed }),
            saved.tabs.allSatisfy({ $0.placement != .fixed })
        else { throw NHDrawerError.invalidData }
        self.store = store
        self.revision = saved.revision
        state = try NHDrawerState(tabs: fixed + saved.tabs)
    }

    /// Refresh host-owned metadata without discarding navigation on surviving tabs.
    public func reload() throws {
        let saved = try store.load()
        guard saved.tabs.allSatisfy({ $0.placement != .fixed }) else { throw NHDrawerError.invalidData }
        var candidate = state
        candidate.tabs = state.tabs.filter { $0.placement == .fixed } + saved.tabs
        try candidate.validate()
        if revision != saved.revision || candidate.tabs != state.tabs { previous = nil }
        revision = saved.revision
        if candidate != state { state = candidate }
    }

    public convenience init(host: any NHDrawerHost, store: any NHDrawerStore) throws {
        try self.init(fixed: host.fixedTabs, store: store)
        try reconcile(Set(host.resources.keys))
    }

    private func apply(remember: Bool = true, _ change: (inout NHDrawerState) throws -> Void) throws {
        var candidate = state
        try change(&candidate)
        try candidate.validate()
        if candidate.tabs != state.tabs {
            revision = try store.save(
                candidate.tabs.filter { $0.placement != .fixed }, expecting: revision)
            if remember { previous = state }
        }
        if candidate != state { state = candidate }
    }

    private func edit(_ id: NHDrawerTabID, _ change: (inout NHDrawerTab) throws -> Void) throws {
        try apply { next in
            guard let i = next.tabs.firstIndex(where: { $0.id == id && $0.placement != .fixed }) else {
                throw NHDrawerError.unavailable
            }
            try change(&next.tabs[i])
        }
    }

    /// Positions are zero-based within the movable tabs, including hidden shortcuts.
    @discardableResult public func createTab(
        title: String, destination: NHDrawerTabID = .group(UUID()),
        placement: NHDrawerTabPlacement = .free, at position: Int? = nil
    ) throws -> NHDrawerTabID {
        guard placement != .fixed else { throw NHDrawerError.unavailable }
        if case .resource(let resource) = destination, catalog?.contains(resource) == false {
            throw NHDrawerError.unavailable
        }
        try apply { next in
            let tab = NHDrawerTab(
                destination, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                placement: placement)
            let first = next.tabs.prefix { $0.placement == .fixed }.count
            let offset = min(max(0, position ?? next.tabs.count), next.tabs.count - first)
            next.tabs.insert(tab, at: first + offset)
            next.selection = destination
            next.search = ""
        }
        return destination
    }

    public func setPinned(_ id: NHDrawerTabID, _ pinned: Bool) throws {
        try edit(id) { $0.placement = pinned ? .pinned : .free }
    }
    public func renameTab(_ id: NHDrawerTabID, to title: String) throws {
        try edit(id) { $0.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    public func setTabColor(_ id: NHDrawerTabID, _ color: NHDrawerColor) throws {
        try edit(id) {
            $0.color = color
            $0.customColor = nil
        }
    }
    public func setCustomTabColor(_ id: NHDrawerTabID, _ hex: String) throws {
        guard hex.utf8.count == 6, hex.allSatisfy(\.isHexDigit) else { throw NHDrawerError.invalidData }
        try edit(id) { $0.customColor = hex.uppercased() }
    }
    public func deleteTab(_ id: NHDrawerTabID) throws {
        try apply { next in
            guard let i = next.tabs.firstIndex(where: { $0.id == id && $0.placement != .fixed }) else {
                throw NHDrawerError.unavailable
            }
            next.tabs.remove(at: i)
        }
    }

    /// Reordering visible tabs preserves the slots occupied by hidden shortcuts.
    public func moveTab(_ id: NHDrawerTabID, to index: Int) throws {
        try apply { next in
            let movable = next.visibleTabs.filter { $0.placement != .fixed }
            guard let source = movable.firstIndex(where: { $0.id == id }), movable.indices.contains(index)
            else {
                throw NHDrawerError.unavailable
            }
            next.tabs = NHDrawerOrder.moving(next.tabs, visible: movable, from: source, to: index)
        }
    }

    /// Accept drops originating in this drawer and still present in its catalog.
    public func dragToken(for resource: NHDrawerResourceID) -> String {
        dragScope + "/" + resource.kind + "/" + resource.id.uuidString
    }

    func droppedResource(_ token: String) -> NHDrawerResourceID? {
        catalog?.first { dragToken(for: $0) == token }
    }

    public func linkResource(_ resource: NHDrawerResourceID, to group: NHDrawerTabID) throws {
        guard catalog?.contains(resource) != false else { throw NHDrawerError.unavailable }
        try edit(group) { tab in
            guard tab.isGroup else { throw NHDrawerError.unavailable }
            if !tab.members.contains(resource) { tab.members.append(resource) }
        }
    }
    public func unlinkResource(_ resource: NHDrawerResourceID, from group: NHDrawerTabID) throws {
        try edit(group) { tab in
            guard tab.isGroup else { throw NHDrawerError.unavailable }
            tab.members.removeAll { $0 == resource }
        }
    }
    public func moveResource(_ resource: NHDrawerResourceID, in group: NHDrawerTabID, to index: Int)
        throws
    {
        try edit(group) { tab in
            guard let old = tab.members.firstIndex(of: resource), tab.members.indices.contains(index)
            else {
                throw NHDrawerError.unavailable
            }
            tab.members.remove(at: old)
            tab.members.insert(resource, at: index)
        }
    }
    public func reconcile(_ resources: Set<NHDrawerResourceID>) throws {
        try apply(remember: false) { $0.reconcile(resources) }
        catalog = resources
    }
    public func undo() throws {
        guard var restored = previous else { return }
        if let catalog { restored.reconcile(catalog) }
        try apply(remember: false) { $0 = restored }
        previous = nil
        objectWillChange.send()
    }
    public func selectTab(_ id: NHDrawerTabID) {
        guard state.visibleTabs.contains(where: { $0.id == id }) else { return }
        state.selection = id
    }
    public func cycle(previous: Bool = false) {
        let tabs = state.visibleTabs
        guard let i = tabs.firstIndex(where: { $0.id == state.selection }) else { return }
        selectTab(tabs[(i + (previous ? tabs.count - 1 : 1)) % tabs.count].id)
    }
    public func search(_ text: String) { state.search = text }
    public func open(_ resource: NHDrawerResourceID) {
        guard catalog?.contains(resource) != false, state.current != resource else { return }
        let id = state.selection
        state.history[id, default: []].append(resource)
    }
    /// A false result tells the host that Escape may hide the drawer.
    @discardableResult public func back() -> Bool {
        let id = state.selection
        if state.current != nil {
            state.history[id]?.removeLast()
            return true
        }
        if !state.search.isEmpty {
            state.search = ""
            return true
        }
        return false
    }
}

public enum NHDrawerOrder {
    public static func moving<T: Equatable>(_ order: [T], visible: [T], from: Int, to: Int) -> [T] {
        guard visible.indices.contains(from), visible.indices.contains(to) else { return order }
        var sorted = visible
        sorted.insert(sorted.remove(at: from), at: to)
        var iterator = sorted.makeIterator()
        return order.map { visible.contains($0) ? iterator.next() ?? $0 : $0 }
    }
}

public enum NHDrawerSearch {
    public static func rank(_ query: String, title: String, metadata: String, output: String = "")
        -> Int?
    {
        if query.isEmpty || title.localizedCaseInsensitiveCompare(query) == .orderedSame { return 0 }
        if title.range(of: query, options: [.caseInsensitive, .anchored]) != nil { return 1 }
        if title.localizedCaseInsensitiveContains(query)
            || metadata.localizedCaseInsensitiveContains(query)
        {
            return 2
        }
        return output.localizedCaseInsensitiveContains(query) ? 3 : nil
    }
}
