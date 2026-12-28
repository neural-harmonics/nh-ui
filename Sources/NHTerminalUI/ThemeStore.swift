import SwiftUI
import TerminalKit

/// A value snapshot. The host owns persistence and publishes the whole change atomically.
public struct NHThemeLibrary: Equatable {
    public var installed: [ShellPalette]
    public var catalog: ThemeCatalog?
    public var favorites: Set<String>
    public var origins: [String: ThemeOrigin]

    public init(
        installed: [ShellPalette] = [], catalog: ThemeCatalog? = nil,
        favorites: Set<String> = [], origins: [String: ThemeOrigin] = [:]
    ) {
        self.installed = installed
        self.catalog = catalog
        self.favorites = favorites
        self.origins = origins
    }

    public static let builtIns: [ShellPalette] = [.midnight, .evergreen, .paper]
    public var themes: [ShellPalette] { Self.builtIns + installed }

    func linkCandidate(for palette: ShellPalette) -> ThemeLink? {
        guard installed.contains(palette), let catalog, let entry = catalog.entries[palette.id],
            !Self.builtIns.contains(where: { $0.id == palette.id }),
            origins[palette.id] != ThemeOrigin(repository: catalog.source.repository, path: entry.path)
        else { return nil }
        return ThemeLink(current: palette, source: catalog.source, entry: entry, previous: origins[palette.id])
    }
}

/// Capture both sides of the proposed link for the confirmation sheet.
struct ThemeLink: Identifiable, Equatable {
    var id: String { current.id }
    let current: ShellPalette
    let source: ThemeSource
    let entry: ThemeCatalog.Entry
    let previous: ThemeOrigin?
}

@MainActor public protocol NHThemeStore: ObservableObject {
    var themeLibrary: NHThemeLibrary { get }
    var themePreviewProject: String { get }
    var profiles: [TerminalProfile] { get }
    func editThemes(_ change: (inout NHThemeLibrary) throws -> Void) throws
    func applyTheme(_ name: String, to profile: TerminalProfile) throws
}

extension NHThemeStore {
    public var themes: [ShellPalette] { themeLibrary.themes }
    public var catalog: ThemeCatalog? { themeLibrary.catalog }
    public var favorites: Set<String> { themeLibrary.favorites }

    @discardableResult
    public func configure(_ catalog: ThemeCatalog?, replacing expected: ThemeSource?, refresh: Bool = false) throws
        -> Int
    {
        var updates = 0
        try editThemes { data in
            guard data.catalog?.source == expected || data.catalog == catalog else {
                throw RemoteFailure("The theme repository changed. Reopen its settings and retry.")
            }
            if refresh, let catalog {
                for index in data.installed.indices {
                    let theme = data.installed[index]
                    guard let entry = catalog.entries[theme.id],
                        data.origins[theme.id]
                            == ThemeOrigin(repository: catalog.source.repository, path: entry.path),
                        entry.palette != theme
                    else { continue }
                    data.installed[index] = entry.palette
                    updates += 1
                }
            }
            data.catalog = catalog
        }
        return updates
    }

    public func install(_ theme: ShellPalette, from source: ThemeSource? = nil) throws {
        try editThemes { data in
            if let existing = data.themes.first(where: { $0.id == theme.id }) {
                guard existing == theme else {
                    throw RemoteFailure("A different theme already uses this name. Rename the imported file.")
                }
                return
            }
            if let source {
                guard data.catalog?.source == source, let entry = data.catalog?.entries[theme.id],
                    entry.palette == theme
                else {
                    throw RemoteFailure("The collection changed. Select the theme again.")
                }
                data.origins[theme.id] = ThemeOrigin(repository: source.repository, path: entry.path)
            }
            data.installed.append(theme)
        }
    }

    func linkTheme(_ proposal: ThemeLink) throws {
        try editThemes { data in
            guard data.linkCandidate(for: proposal.current) == proposal,
                let index = data.installed.firstIndex(of: proposal.current)
            else {
                throw RemoteFailure("The theme or repository changed. Review the theme again.")
            }
            data.installed[index] = proposal.entry.palette
            data.origins[proposal.id] = ThemeOrigin(
                repository: proposal.source.repository, path: proposal.entry.path)
        }
    }

    public func favorite(_ name: String) throws {
        try editThemes { data in
            if !data.favorites.insert(name).inserted { data.favorites.remove(name) }
        }
    }
}
