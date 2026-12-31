import Foundation

public struct NHDrawerResourceID: Codable, Hashable {
    public let kind: String
    public let id: UUID
    public init(_ kind: String, _ id: UUID) {
        self.kind = kind
        self.id = id
    }
}

public enum NHDrawerTabID: Codable, Hashable {
    case fixed(String)
    case group(UUID)
    case resource(NHDrawerResourceID)
}

public enum NHDrawerTabPlacement: String, Codable { case fixed, pinned, free }
public enum NHDrawerColor: String, Codable, CaseIterable {
    case automatic, theme, mint, blue, purple, orange, pink, yellow, red, green
}

public struct NHDrawerTab: Identifiable, Codable, Equatable {
    public let id: NHDrawerTabID
    public package(set) var title: String
    public package(set) var placement: NHDrawerTabPlacement
    public package(set) var color: NHDrawerColor
    /// Opaque sRGB, six hexadecimal digits. Older libraries only have a preset.
    public package(set) var customColor: String?
    public package(set) var members: [NHDrawerResourceID]

    public init(
        _ id: NHDrawerTabID, title: String, placement: NHDrawerTabPlacement,
        color: NHDrawerColor = .automatic, customColor: String? = nil, members: [NHDrawerResourceID] = []
    ) {
        self.id = id
        self.title = title
        self.placement = placement
        self.color = color
        self.customColor = customColor
        self.members = members
    }

    public var isGroup: Bool {
        if case .group = id { return true }
        return false
    }
}

public enum NHDrawerError: LocalizedError {
    case invalidName, unavailable, stale, invalidData
    public var errorDescription: String? {
        switch self {
        case .invalidName: return "Choose a unique, nonempty group name."
        case .unavailable: return "This tab or resource is unavailable."
        case .stale: return "The library changed. Reload it before saving."
        case .invalidData: return "Invalid drawer data. Restore the library from a backup."
        }
    }
}

public struct NHDrawerState: Equatable {
    public package(set) var tabs: [NHDrawerTab]
    public package(set) var selection: NHDrawerTabID
    private var searches: [NHDrawerTabID: String] = [:]
    public package(set) var search: String {
        get { searches[selection] ?? "" }
        set { searches[selection] = newValue.isEmpty ? nil : newValue }
    }
    public package(set) var history: [NHDrawerTabID: [NHDrawerResourceID]] = [:]
    public var current: NHDrawerResourceID? { history[selection]?.last }
    public var selectedTab: NHDrawerTab { tabs.first { $0.id == selection } ?? tabs[0] }

    package init(tabs: [NHDrawerTab]) throws {
        guard let first = tabs.first, first.placement == .fixed else { throw NHDrawerError.invalidData }
        self.tabs = tabs
        selection = first.id
        try validate()
    }

    public var visibleTabs: [NHDrawerTab] { Self.visible(tabs) }

    public static func visible(_ tabs: [NHDrawerTab]) -> [NHDrawerTab] {
        let linked = Set(tabs.flatMap(\.members))
        return tabs.filter {
            if case .resource(let id) = $0.id { return $0.placement == .pinned || !linked.contains(id) }
            return true
        }
    }

    package mutating func validate() throws {
        guard Set(tabs.map(\.id)).count == tabs.count else { throw NHDrawerError.invalidData }
        var names = Set<String>()
        var movable = false
        for tab in tabs {
            let name = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name == tab.title else { throw NHDrawerError.invalidName }
            if case .fixed = tab.id {
                guard !movable, tab.placement == .fixed else { throw NHDrawerError.invalidData }
            } else {
                movable = true
                guard tab.placement != .fixed else { throw NHDrawerError.invalidData }
            }
            if tab.isGroup && !names.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted {
                throw NHDrawerError.invalidName
            }
            guard tab.isGroup || tab.members.isEmpty, Set(tab.members).count == tab.members.count else {
                throw NHDrawerError.invalidData
            }
        }
        let origin = current
        let ids = Set(tabs.map(\.id))
        history = history.filter { ids.contains($0.key) }
        searches = searches.filter { ids.contains($0.key) }
        if !visibleTabs.contains(where: { $0.id == selection }) {
            if case .resource(let id) = selection {
                selection = tabs.first { $0.members.contains(id) }?.id ?? tabs[0].id
            } else {
                selection = tabs.first { origin.map($0.members.contains) == true }?.id ?? tabs[0].id
            }
        }
    }

    package mutating func reconcile(_ catalog: Set<NHDrawerResourceID>) {
        tabs.removeAll {
            if case .resource(let id) = $0.id { return !catalog.contains(id) }
            return false
        }
        for i in tabs.indices { tabs[i].members.removeAll { !catalog.contains($0) } }
        history = history.mapValues { $0.filter(catalog.contains) }
    }
}
