import SwiftUI

public enum NHDrawerPresentation: String, CaseIterable {
    case center = "Center"
    case compact = "Compact"
    case left = "Left Side"
    case right = "Right Side"

    public func frame(in area: CGRect) -> CGRect {
        let side = self == .left || self == .right
        let width = min(area.width, max(620, area.width * (side ? 0.36 : self == .compact ? 0.48 : 0.72)))
        let height = min(area.height, max(420, area.height * (side ? 1 : self == .compact ? 0.5 : 0.76)))
        let x = self == .left ? area.minX : self == .right ? area.maxX - width : area.midX - width / 2
        return CGRect(x: x, y: area.midY - height / 2, width: width, height: height).integral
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

    public func position(_ presentation: NHDrawerPresentation) {
        guard let window, !window.styleMask.contains(.fullScreen),
            let screen = window.screen ?? NSScreen.main
        else { return }
        window.setFrame(presentation.frame(in: screen.visibleFrame), display: true)
    }

    public func show() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        NSApp.activate()
        guard let window else { reopen?(); return }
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
