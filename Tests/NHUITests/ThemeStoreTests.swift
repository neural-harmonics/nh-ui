import XCTest
import TerminalKit
@testable import NHTerminalUI

final class ThemeStoreTests: XCTestCase {
    func testCommandBlocksOverrideAllPanesWithoutChangingTheirAppearance() {
        struct Overrides: NHTerminalOverrides {
            var integration, blinkOverride, blocksOverride: Bool?
            var themeOverride, familyOverride: String?
            var pointsOverride, scrollbackOverride: Int?
            var shapeOverride: TerminalProfile.Shape?
        }
        var item = Overrides(themeOverride: "Paper", pointsOverride: 22)
        let choices: [Bool?] = [nil, false, true]
        for inherited in choices {
            let base = TerminalProfile(points: 12, theme: "Evergreen", blocks: inherited)
            for choice in choices {
                item.blocksOverride = choice
                var expected = base
                expected.blocks = choice ?? inherited
                XCTAssertEqual(item.applyingOverrides(to: base, explicitProfile: true), expected)
                expected.theme = "Paper"
                expected.points = 22
                XCTAssertEqual(item.applyingOverrides(to: base), expected)
            }
            item.resetAppearance()
            XCTAssertEqual(item.applyingOverrides(to: base, explicitProfile: true), base)
            item.themeOverride = "Paper"
            item.pointsOverride = 22
        }
    }

    @MainActor private final class Store: NHThemeStore {
        var themeLibrary = NHThemeLibrary()
        let themePreviewProject = "Example"
        let profiles = [TerminalProfile()]
        var failWrites = false
        func editThemes(_ change: (inout NHThemeLibrary) throws -> Void) throws {
            var next = themeLibrary
            try change(&next)
            if failWrites { throw CocoaError(.fileWriteNoPermission) }
            themeLibrary = next
        }
        func applyTheme(_ name: String, to profile: TerminalProfile) throws {
            XCTFail("Changing the catalog must never apply a profile")
        }
    }

    private func palette(_ name: String, _ foreground: Int) -> ShellPalette {
        var value = ShellPalette.midnight
        value.id = name
        value.foreground = foreground
        return value
    }

    private func catalog(_ revision: String, _ entries: [ShellPalette], folder: String = "schemes") -> ThemeCatalog {
        let source = ThemeSource(repository: "https://example.org/themes", folder: folder, revision: revision)
        return ThemeCatalog(source: source, entries: Dictionary(uniqueKeysWithValues: entries.map {
            ($0.id, ThemeCatalog.Entry(path: folder + "/" + $0.id + ".itermcolors", palette: $0))
        }), skipped: 0)
    }

    @MainActor func testOnlyExplicitLinkReplacesLocalColors() async throws {
        let store = Store()
        let local = palette("Ocean", 0x101010)
        let first = catalog("1", [local, palette("Midnight", 0x111111)])
        try store.install(local)
        try store.configure(first, replacing: nil)
        XCTAssertNil(store.themeLibrary.linkCandidate(for: .midnight))
        XCTAssertThrowsError(try store.install(first.entries["Midnight"]!.palette, from: first.source))
        let original = try XCTUnwrap(store.themeLibrary.linkCandidate(for: local))
        let changed = palette("Ocean", 0xABCDEF)
        let second = catalog("2", [changed])
        XCTAssertEqual(try store.configure(second, replacing: first.source, refresh: true), 0)
        XCTAssertThrowsError(try store.linkTheme(original))
        XCTAssertThrowsError(try store.install(changed, from: second.source))
        XCTAssertEqual(store.themeLibrary.installed, [local])
        let proposal = try XCTUnwrap(store.themeLibrary.linkCandidate(for: local))
        try store.linkTheme(proposal)
        XCTAssertNil(store.themeLibrary.linkCandidate(for: changed))
        XCTAssertEqual(store.themeLibrary.installed, [changed])
        XCTAssertEqual(try store.configure(first, replacing: second.source, refresh: true), 1)
        XCTAssertEqual(store.themeLibrary.installed, [local])
    }

    @MainActor func testRefreshIsAtomicAndScopedToStoreAndSource() async throws {
        let store = Store(), other = Store()
        let initial = palette("Ocean", 1), next = palette("Ocean", 2)
        let first = catalog("1", [initial]), second = catalog("2", [next])
        try store.configure(first, replacing: nil)
        try store.install(initial, from: first.source)
        try store.favorite(initial.id)
        let before = store.themeLibrary
        store.failWrites = true
        XCTAssertThrowsError(try store.configure(second, replacing: first.source, refresh: true))
        XCTAssertEqual(store.themeLibrary, before)
        store.failWrites = false
        let missing = catalog("3", [palette("Sky", 3)])
        try store.configure(missing, replacing: first.source, refresh: true)
        XCTAssertThrowsError(try store.install(next, from: first.source))
        let moved = catalog("4", [next], folder: "other")
        XCTAssertEqual(try store.configure(moved, replacing: missing.source, refresh: true), 0)
        XCTAssertEqual(store.themeLibrary.installed, [initial])
        XCTAssertThrowsError(try store.configure(nil, replacing: first.source))
        try store.configure(nil, replacing: moved.source)
        XCTAssertEqual(store.themeLibrary.installed, [initial])
        XCTAssertEqual(store.favorites, ["Ocean"])
        XCTAssertEqual(other.themeLibrary, NHThemeLibrary())
    }
}
