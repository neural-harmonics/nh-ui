import NHWindows
import SwiftUI

public enum NHDrawerPresentation: String, CaseIterable {
    case center = "Center"
    case compact = "Compact"
    case left = "Left Side"
    case right = "Right Side"

    public func frame(in area: CGRect, expanded: Bool = false, minimum: CGSize = .zero) -> CGRect {
        let dock: Bool? = self == .left ? false : self == .right ? true : nil
        let placement = NHDisplayPlacement(
            floating: self == .compact ? .compact : .center,
            dockRight: dock, dockWidth: max(minimum.width, 420))
        var rect = placement.frame(in: area, expanded: expanded)
        if rect.width < minimum.width { rect.size.width = minimum.width }
        if rect.height < minimum.height { rect.size.height = minimum.height }
        return NHDisplayPlacement.clamp(rect, to: area)
    }
}

@MainActor public final class NHDrawerWindowController: ObservableObject {
    public private(set) weak var window: NSWindow?
    public var reopen: (() -> Void)?
    private var previous: NSRunningApplication?
    public init() {}

    public func attach(_ window: NSWindow) {
        self.window = window
    }

    public func position(_ presentation: NHDrawerPresentation, expanded: Bool = false) {
        guard let window, !window.styleMask.contains(.fullScreen),
            let screen = NSScreen.screens.first(where: {
                $0.nhPlacementKey == UserDefaults.standard.string(forKey: "drawerDisplay")
            }) ?? window.screen ?? NSScreen.main
        else { return }
        window.setFrame(
            presentation.frame(in: screen.visibleFrame, expanded: expanded, minimum: window.minSize), display: true)
    }

    public func show() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        NSApp.activate()
        guard let window else {
            reopen?()
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    public func hide() {
        window?.orderOut(nil)
        previous?.activate()
        previous = nil
    }

    public func toggle() {
        if window?.isVisible == true { hide() } else { show() }
    }
}
