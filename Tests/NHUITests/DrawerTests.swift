import NHDrawer
import NHTerminalUI
import NHUI
import SwiftUI
import XCTest

final class DrawerTests: XCTestCase {
    let fixed = [NHDrawerTab(.fixed("all"), title: "Terminals", placement: .fixed)]

    @MainActor final class Memory: NHDrawerStore {
        var tabs = [NHDrawerTab]()
        var revision: UUID?
        var failing = false
        func load() -> (tabs: [NHDrawerTab], revision: UUID?) { (tabs, revision) }
        func save(_ tabs: [NHDrawerTab], expecting revision: UUID?) throws -> UUID {
            guard revision == self.revision, !failing else { throw NHDrawerError.stale }
            self.tabs = tabs
            let next = UUID()
            self.revision = next
            return next
        }
    }

    @MainActor func testGroupColors() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("groups.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = NHDrawerFileStore(url: file)
        let drawer = try NHDrawerService(fixed: fixed, store: store)
        let group = try drawer.createTab(title: "Test")
        let other = try drawer.createTab(title: "Other")
        func saved() throws -> NHDrawerTab {
            let loaded = try NHDrawerService(fixed: fixed, store: store)
            return try XCTUnwrap(loaded.state.tabs.first { $0.id == group })
        }
        XCTAssertNil(try saved().customColor)
        let view = NSHostingView(rootView: NHDrawerView(service: drawer) { EmptyView() })
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 100)
        func sensor(_ view: NSView) -> NHDrawerPointer.Sensor? {
            if let tab = view as? NHDrawerPointer.Sensor, tab.input?.item.name == "Test" { return tab }
            return view.subviews.lazy.compactMap(sensor).first
        }
        func menu() throws -> NSMenu {
            view.layoutSubtreeIfNeeded()
            let target = try XCTUnwrap(sensor(view))
            return try XCTUnwrap(target.menu(for: NSEvent()))
        }
        for preset in [NHResourceColor.mint, .purple, .blue] {
            let palette = try XCTUnwrap(try menu().item(withTitle: "Tab color")?.submenu)
            XCTAssertEqual(palette.selectionMode, .selectOne)
            palette.performActionForItem(at: try XCTUnwrap(NHResourceColor.allCases.firstIndex(of: preset)))
            XCTAssertEqual(try saved().color.rawValue, preset.rawValue)
            XCTAssertEqual(drawer.state.selection, other)
        }
        try drawer.setCustomTabColor(group, "9c4Fe0")
        XCTAssertEqual(try saved().customColor, "9C4FE0")
        XCTAssertThrowsError(try drawer.setCustomTabColor(group, "bad"))
        XCTAssertEqual(try menu().item(withTitle: "Custom Color…")?.state, .on)
        try drawer.setTabColor(group, .theme)
        XCTAssertNil(try saved().customColor)
        try drawer.undo()
        XCTAssertEqual(try saved().customColor, "9C4FE0")
        try drawer.setTabColor(group, .automatic)
        XCTAssertNil(try saved().customColor)
    }

    @MainActor func testVisibilityAndUndo() async throws {
        let store = Memory()
        let drawer = try NHDrawerService(fixed: fixed, store: store)
        let shell = NHDrawerResourceID("terminal", UUID())
        let layout = NHDrawerResourceID("layout", shell.id)
        let a = try drawer.createTab(title: " A ")
        let shortcut = try drawer.createTab(title: "Shell", destination: .resource(shell), placement: .pinned)
        let b = try drawer.createTab(title: "B")
        try drawer.linkResource(shell, to: a)
        let revision = store.revision
        try drawer.linkResource(shell, to: a)
        try drawer.setPinned(shortcut, true)
        XCTAssertEqual(store.revision, revision)
        drawer.selectTab(shortcut)
        try drawer.setPinned(shortcut, false)
        XCTAssertEqual(drawer.state.selection, a)
        try drawer.moveTab(b, to: 0)
        XCTAssertEqual(drawer.state.tabs.map(\.id), [fixed[0].id, b, shortcut, a])
        try drawer.linkResource(layout, to: a)
        try drawer.moveResource(layout, in: a, to: 0)
        try drawer.renameTab(a, to: "Build")
        try drawer.setTabColor(a, .mint)
        try drawer.deleteTab(a)
        try drawer.reconcile([layout])
        try drawer.undo()
        XCTAssertEqual(drawer.state.selectedTab.members, [layout])
        XCTAssertEqual(drawer.state.selectedTab.color, .mint)
        XCTAssertEqual(drawer.state.visibleTabs.count, 3)
        XCTAssertEqual(try NHDrawerService(fixed: fixed, store: store).state.tabs, drawer.state.tabs)
    }

    @MainActor func testFailedWriteAndNavigation() async throws {
        let store = Memory()
        let service = try NHDrawerService(fixed: fixed, store: store)
        let group = try service.createTab(title: "Dev")
        XCTAssertThrowsError(try service.createTab(title: " dev "))
        XCTAssertThrowsError(try service.deleteTab(fixed[0].id))
        service.search("abc")
        service.open(.init("project", UUID()))
        let snapshot = service.state
        store.failing = true
        XCTAssertThrowsError(try service.renameTab(group, to: "Changed"))
        XCTAssertEqual(service.state, snapshot)
        service.cycle()
        XCTAssertEqual(service.state.selection, fixed[0].id)
        service.cycle(previous: true)
        XCTAssertTrue(service.back())
        service.search("term")
        XCTAssertTrue(service.back())
        XCTAssertFalse(service.back())
    }

    @MainActor func testFileRevisionAndCorruption() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("drawer.json")
        let store = NHDrawerFileStore(url: file)
        let a = try NHDrawerService(fixed: fixed, store: store)
        let b = try NHDrawerService(fixed: fixed, store: NHDrawerFileStore(url: file))
        try a.createTab(title: "A")
        XCTAssertThrowsError(try b.createTab(title: "B"))
        XCTAssertEqual(try store.load().tabs.map(\.title), ["A"])
        try Data("broken".utf8).write(to: file)
        XCTAssertThrowsError(try a.createTab(title: "C"))
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
    }

    func testAppearanceContract() {
        XCTAssertEqual(NHDragBarStyle.standard.height, 46)
        XCTAssertEqual(NHDragBarStyle.mini.height, 32)
        XCTAssertEqual(NHTheme.allCases.map(\.rawValue), ["Graphite", "Tide", "Ember", "Charcoal"])
    }
}

extension DrawerTests {
    @MainActor func testSearchAndOriginSurviveTabChanges() async throws {
        let drawer = try NHDrawerService(fixed: fixed, store: Memory())
        let group = try drawer.createTab(title: "Build")
        let resource = NHDrawerResourceID("terminal", UUID())
        drawer.search("workspace")
        drawer.open(resource)
        drawer.cycle()
        XCTAssertEqual(drawer.state.search, "")
        drawer.selectTab(group)
        XCTAssertEqual(drawer.state.current, resource)
        XCTAssertTrue(drawer.back())
        XCTAssertEqual(drawer.state.search, "workspace")
        XCTAssertTrue(drawer.back())
        XCTAssertFalse(drawer.back())
    }

    func testStartupCommandAndDrawerBounds() throws {
        XCTAssertThrowsError(try NHTerminalValidation.startup("a\nb"))
        XCTAssertThrowsError(try NHTerminalValidation.startup(String(repeating: "🙂", count: 2049)))
        XCTAssertNil(try NHTerminalValidation.startup("  "))
        XCTAssertEqual(try NHTerminalValidation.startup("echo hello"), "echo hello")
        let area = CGRect(x: -1440, y: 30, width: 1440, height: 850)
        for layout in NHDrawerPresentation.allCases { XCTAssertTrue(area.contains(layout.frame(in: area))) }
        XCTAssertEqual(NHDrawerPresentation.left.frame(in: area).minX, area.minX)
        XCTAssertEqual(NHDrawerPresentation.right.frame(in: area).maxX, area.maxX)
    }
}

extension DrawerTests {
    @MainActor func testTypedIdentityReconcileAndHistoryOnReload() async throws {
        let store = Memory()
        let drawer = try NHDrawerService(fixed: fixed, store: store)
        let id = UUID()
        let terminal = NHDrawerResourceID("terminal", id)
        let layout = NHDrawerResourceID("layout", id)
        try drawer.reconcile([terminal, layout])
        let group = try drawer.createTab(title: "Development", destination: .group(id))
        try drawer.linkResource(terminal, to: group)
        try drawer.linkResource(layout, to: group)
        let shortcut = try drawer.createTab(title: "Pane", destination: .resource(terminal), placement: .pinned)
        try drawer.setPinned(shortcut, false)
        XCTAssertEqual(drawer.state.selection, group)
        drawer.search("dev")
        drawer.open(terminal)
        drawer.open(layout)
        try drawer.reconcile([terminal])
        XCTAssertEqual(drawer.state.current, terminal)
        XCTAssertEqual(drawer.state.selectedTab.members, [terminal])
        try drawer.reload()
        XCTAssertTrue(drawer.back())
        XCTAssertEqual(drawer.state.search, "dev")
        try drawer.unlinkResource(terminal, from: group)
        XCTAssertEqual(drawer.state.visibleTabs.map(\.id), [fixed[0].id, group, shortcut])
        XCTAssertThrowsError(try drawer.linkResource(layout, to: group))
    }

    func testHoverAndDrawerStayOnSecondaryDisplay() throws {
        let area = CGRect(x: -1280, y: 25, width: 1280, height: 760)
        for x: CGFloat in [area.minX, area.midX, area.maxX - 25] {
            let frame = try XCTUnwrap(nhPreviewPopupFrame(
                beside: CGRect(x: x, y: area.maxY - 12, width: 24, height: 12), in: area, aspectRatio: 1.5))
            XCTAssertTrue(area.contains(frame))
        }
        let compact = NHDrawerPresentation.compact
        XCTAssertGreaterThan(compact.frame(in: area, expanded: true).height, compact.frame(in: area).height)
        for mode in NHDrawerPresentation.allCases {
            let frame = mode.frame(in: area, minimum: CGSize(width: 620, height: 420))
            XCTAssertTrue(area.contains(frame))
            XCTAssertGreaterThanOrEqual(frame.width, 620)
            XCTAssertGreaterThanOrEqual(frame.height, 420)
        }
    }
}

extension DrawerTests {
    func testLocationAndRank() {
        let location = NHTerminalLocation(host: nil, folder: "/srv", shell: "/bin/bash")
        XCTAssertNotEqual(location, NHTerminalLocation(host: "build", folder: "/srv", shell: "/bin/bash"))
        XCTAssertNotEqual(location, NHTerminalLocation(host: nil, folder: "/tmp", shell: "/bin/bash"))
        XCTAssertNotEqual(location, NHTerminalLocation(host: nil, folder: "/srv", shell: "/bin/zsh"))
        XCTAssertEqual(NHDrawerSearch.rank("api", title: "API", metadata: ""), 0)
        XCTAssertEqual(NHDrawerSearch.rank("api", title: "API tests", metadata: ""), 1)
        XCTAssertEqual(NHDrawerSearch.rank("api", title: "Build", metadata: "/src/API"), 2)
        XCTAssertNil(NHDrawerSearch.rank("api", title: "Build", metadata: "/src"))
    }

    func testPerDisplayFramesAndSizeChanges() {
        let area = CGRect(x: -1600, y: 48, width: 1600, height: 980)
        let moved = CGRect(x: -1450, y: 140, width: 780, height: 510)
        var placement = NHDisplayPlacement()
        placement.move(moved, in: area, expanded: false)
        placement.floating = .compact
        placement.remember(CGRect(x: -1600, y: 48, width: 700, height: 450), in: area)
        placement.floating = .center
        XCTAssertEqual(placement.frame(in: area, expanded: false), moved)
        let small = CGRect(x: 0, y: 24, width: 640, height: 480)
        XCTAssertTrue(small.contains(placement.frame(in: small, expanded: false)))
        XCTAssertEqual(placement.frame(in: area, expanded: false), moved)
    }

    func testThemeContrast() {
        for theme in NHTheme.allCases {
            for dark in [true, false] {
                let base = NHPalette(theme: theme.rawValue, dark: dark, increasedContrast: false)
                let high = NHPalette(theme: theme.rawValue, dark: dark, increasedContrast: true)
                XCTAssertNotEqual(base.rim, high.rim)
                XCTAssertNotEqual(base.field, high.field)
                XCTAssertNotEqual(base.workflowRunning, high.workflowRunning)
            }
        }
    }
}
