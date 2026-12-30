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

public typealias NHDrawerOpeningFocus = NHOpeningFocus

@MainActor public final class NHDrawerWindowController: NSObject, ObservableObject {
    public private(set) weak var window: NSWindow?
    public var reopen: (() -> Void)?
    private var previous: NSRunningApplication?
    private let openingFocus = NHDrawerOpeningFocus()
    private var focusOnReopen = false
    private var mode: NHDrawerPresentation = .center
    private var expanded = false
    private var applying = false
    private var area: CGRect?
    private var screenKey: String?
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func attach(_ window: NSWindow, legacyFrame: String? = nil, expanded: Bool = false) {
        if self.window !== window {
            if focusOnReopen { openingFocus.cancel() } else { openingFocus.begin(in: window) }
            focusOnReopen = false
        }
        if let legacyFrame, !defaults.bool(forKey: legacyFrame + ".imported"),
            window.setFrameUsingName(legacyFrame), let screen = window.screen
        {
            var value = placement(on: screen)
            value.move(window.frame, in: screen.visibleFrame, expanded: expanded)
            if let data = try? JSONEncoder().encode(value) {
                defaults.set(data, forKey: placementKey(screen))
                defaults.set(true, forKey: legacyFrame + ".imported")
            }
        }
        let center = NotificationCenter.default
        center.removeObserver(self)
        self.window = window
        for event in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification] {
            center.addObserver(self, selector: #selector(remember), name: event, object: window)
        }
        center.addObserver(
            self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func placementKey(_ screen: NSScreen) -> String {
        "drawer.frame." + screen.nhPlacementKey + "." + mode.rawValue
    }

    private func placement(on screen: NSScreen) -> NHDisplayPlacement {
        if let data = defaults.data(forKey: placementKey(screen)),
            let saved = try? JSONDecoder().decode(NHDisplayPlacement.self, from: data)
        {
            return saved
        }
        return NHDisplayPlacement(
            floating: mode == .compact ? .compact : .center,
            dockRight: mode == .left ? false : mode == .right ? true : nil,
            dockWidth: max(window?.minSize.width ?? 0, 420))
    }

    @objc private func remember() {
        guard !applying, let window, let screen = window.screen, !window.isZoomed,
            !window.styleMask.contains(.fullScreen), !window.inLiveResize,
            screen.nhPlacementKey != screenKey || screen.visibleFrame == area
        else { return }
        var value = placement(on: screen)
        value.move(window.frame, in: screen.visibleFrame, expanded: expanded)
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: placementKey(screen))
        }
        area = screen.visibleFrame
        screenKey = screen.nhPlacementKey
    }

    @objc private func displaysChanged() { position(mode, expanded: expanded) }

    public func reset(_ presentation: NHDrawerPresentation, expanded: Bool) {
        position(presentation, expanded: expanded, reset: true)
    }

    public func position(
        _ presentation: NHDrawerPresentation, expanded: Bool = false, reset: Bool = false
    ) {
        guard let window, !window.styleMask.contains(.fullScreen),
            let screen = NSScreen.screens.first(where: {
                $0.nhPlacementKey == defaults.string(forKey: "drawerDisplay")
            }) ?? window.screen ?? NSScreen.main
        else { return }
        applying = true
        defer { applying = false }
        mode = presentation
        self.expanded = expanded
        screenKey = screen.nhPlacementKey
        area = screen.visibleFrame
        if reset { defaults.removeObject(forKey: placementKey(screen)) }
        var frame = placement(on: screen).frame(in: screen.visibleFrame, expanded: expanded)
        frame.size.width = max(frame.width, window.minSize.width)
        frame.size.height = max(frame.height, window.minSize.height)
        window.setFrame(NHDisplayPlacement.clamp(frame, to: screen.visibleFrame), display: true)
    }

    public func show(focusingContent: Bool = false) {
        let opening = window?.isVisible != true || window?.isMiniaturized == true
        if focusingContent { openingFocus.cancel() }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        NSApp.activate()
        guard let window else {
            focusOnReopen = focusingContent
            reopen?()
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if opening && !focusingContent { openingFocus.begin(in: window) }
    }

    public func hide() {
        openingFocus.cancel()
        if let window { NHWindowFocusController.reset(in: window) }
        window?.orderOut(nil)
        previous?.activate()
        previous = nil
    }

    public func toggle() {
        if window?.isVisible == true { hide() } else { show() }
    }
}
