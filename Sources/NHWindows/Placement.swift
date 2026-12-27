import AppKit
import ColorSync

public protocol NHWindowSizePolicy {
    func minimum(in screen: CGRect) -> CGSize
    func frame(in screen: CGRect, defaults: UserDefaults) -> CGRect
    func save(_ size: CGSize, defaults: UserDefaults)
}

extension NSScreen {
    public var nhPlacementKey: String {
        let id = (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let identifier = id.flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }
            .map { CFUUIDCreateString(nil, $0) as String }
        return "workspace.display.v1." + (identifier ?? localizedName)
    }
}

public struct NHDetachedWindowSizing {
    public init(identity: String, minimum: CGSize) {
        self.identity = identity
        self.minimum = minimum
    }
    public let identity: String
    public let minimum: CGSize
    public var key: String { "detached.size." + identity }

    public func save(_ size: CGSize, defaults: UserDefaults = .standard) {
        defaults.set([Double(size.width), Double(size.height)], forKey: key)
    }

    private func initialSize(in area: CGRect) -> CGSize {
        CGSize(width: min(940, (area.width * 0.56).rounded()), height: min(650, (area.height * 0.60).rounded()))
    }

    // Earlier console builds saved the display height on Dock. Only repair
    // an exact match on the recorded display, keeping the independently saved width.
    public func recoverExpandedHeight(in area: CGRect, defaults: UserDefaults = .standard) {
        guard let pair = defaults.array(forKey: key) as? [Double], pair.count == 2,
            pair[0].isFinite, pair[0] > 0, abs(pair[1] - area.height) <= 1
        else { return }
        save(CGSize(width: pair[0], height: max(minimum.height, initialSize(in: area).height)), defaults: defaults)
    }

    public func frame(
        in area: CGRect, topLeft: CGPoint? = nil, preferred: CGSize? = nil, defaults: UserDefaults = .standard
    ) -> CGRect {
        var size = initialSize(in: area)
        if let preferred {
            size = preferred
        } else if let pair = defaults.array(forKey: key) as? [Double], pair.count == 2,
            pair.allSatisfy({ $0.isFinite && $0 > 0 })
        {
            size = CGSize(width: pair[0], height: pair[1])
        }
        size.width = min(area.width, max(minimum.width, size.width))
        size.height = min(area.height, max(minimum.height, size.height))
        let x = topLeft?.x ?? area.midX - size.width / 2
        let y = topLeft.map { $0.y - size.height } ?? area.midY - size.height / 2
        return CGRect(
            x: max(area.minX, min(x, area.maxX - size.width)),
            y: max(area.minY, min(y, area.maxY - size.height)), width: size.width, height: size.height)
    }
}

/// Bound to the window, independent of its content and delegate. AppKit's frame
/// autosave can include tiling state, so only restore ordinary geometry here.
@MainActor private final class WindowPlacement: NSObject {
    static var association: UInt8 = 0
    weak var window: NSWindow?
    let policy: NHDetachedWindowSizing
    let custom: (any NHWindowSizePolicy)?
    let fixedSize: CGSize?
    let protectsUserFrame: Bool
    private var applying = false
    private var transitioning = false
    private var lastFit = CGRect.zero
    private var displayAreas: [CGRect] = []
    private var pendingRestore = false
    private var positionKey: String { "window.position." + policy.identity }

    init(
        _ window: NSWindow, identity: String, minimum: CGSize, protectsUserFrame: Bool,
        custom: (any NHWindowSizePolicy)?
    ) {
        self.protectsUserFrame = protectsUserFrame
        self.window = window
        self.custom = custom
        policy = NHDetachedWindowSizing(identity: identity, minimum: minimum)
        fixedSize = window.styleMask.contains(.resizable) ? nil : window.frame.size
        super.init()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(resized), name: NSWindow.didEndLiveResizeNotification, object: window)
        center.addObserver(self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: window)
        // Dock closes the console. Its frame may already reflect a temporary
        // vertical expansion, so only completed resize gestures own its size.
        if !protectsUserFrame {
            center.addObserver(self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: window)
        }
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(beginTransition), name: name, object: window)
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(endTransition), name: name, object: window)
        }
        center.addObserver(
            self, selector: #selector(displayChanged), name: NSWindow.didChangeScreenNotification, object: window)
        center.addObserver(
            self, selector: #selector(displayChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    private var normal: Bool {
        guard let window else { return false }
        return !applying && !transitioning && !window.styleMask.contains(.fullScreen) && !window.isMiniaturized
            && !window.isZoomed
    }

    @objc private func beginTransition() { transitioning = true }
    @objc private func endTransition() {
        transitioning = false
        if pendingRestore, let window, !window.styleMask.contains(.fullScreen), let screen = window.screen {
            restore(screen)
        } else {
            displayChanged()
        }
    }

    @objc private func resized() {
        guard normal, let window else { return }
        if custom != nil, let area = window.screen?.visibleFrame {
            guard displayAreas == NSScreen.screens.map(\.visibleFrame),
                window.frame.width < area.width - 1
            else { return }
            // A tile touches the display edge. A width drag on an expanded
            // window still owns its width when it stays clear of those edges.
            if window.frame.height >= area.height - 1,
                window.frame.minX <= area.minX + 1 || window.frame.maxX >= area.maxX - 1
            {
                return
            }
        }
        if protectsUserFrame, let area = window.screen?.visibleFrame,
            window.frame.height >= area.height - 1, lastFit.height < area.height - 1
        {
            // A width drag on a vertically expanded window must keep the normal height.
            var normalFrame = lastFit
            normalFrame.origin.x = window.frame.minX
            normalFrame.size.width = window.frame.width
            guard normalFrame.width != lastFit.width else { return }
            saveSize(normalFrame.size)
            savePosition(normalFrame)
            return
        }
        saveSize(window.frame.size)
        savePosition()
    }

    private func saveSize(_ size: CGSize) {
        if let custom { custom.save(size, defaults: .standard) } else if fixedSize == nil { policy.save(size) }
    }

    @objc private func moved() {
        guard normal, let window, window.isVisible, !window.inLiveResize,
            window.frame.size == lastFit.size, window.frame.origin != lastFit.origin
        else { return }
        if let custom {
            guard displayAreas == NSScreen.screens.map(\.visibleFrame) else { return }
            custom.save(window.frame.size, defaults: .standard)
        }
        savePosition()
    }

    @objc private func closing() {
        guard normal, let window, window.frame != lastFit else { return }
        if window.frame.size != lastFit.size { resized() } else { savePosition() }
    }

    private func savePosition(_ frame: CGRect? = nil) {
        guard let window, let screen = window.screen else { return }
        lastFit = frame ?? window.frame
        let area = screen.visibleFrame
        UserDefaults.standard.set(
            [
                "display": screen.nhPlacementKey, "left": lastFit.minX - area.minX,
                "top": area.maxY - lastFit.maxY, "visibleHeight": area.height,
            ], forKey: positionKey)
    }

    @objc private func displayChanged() {
        guard !applying, !transitioning, let window, window.isVisible, !window.inLiveResize,
            !window.styleMask.contains(.fullScreen), let screen = window.screen
        else { return }
        // A second window may have saved a newer size for the same resource.
        // Keep this window's own frame when the display changes.
        if custom != nil && window.isZoomed { return }
        fit(
            screen, topLeft: CGPoint(x: window.frame.minX, y: window.frame.maxY),
            preferred: custom == nil ? nil : lastFit.size)
    }

    func restore(_ origin: NSScreen) {
        if custom != nil, window?.styleMask.contains(.fullScreen) == true {
            pendingRestore = true
            return
        }
        pendingRestore = false
        let prefs = UserDefaults.standard
        var screen = origin
        var point: CGPoint?
        if let saved = prefs.dictionary(forKey: positionKey) {
            if let display = saved["display"] as? String,
                let match = NSScreen.screens.first(where: { $0.nhPlacementKey == display }),
                let left = saved["left"] as? Double, let top = saved["top"] as? Double,
                left.isFinite, top.isFinite
            {
                screen = match
                point = CGPoint(x: screen.visibleFrame.minX + left, y: screen.visibleFrame.maxY - top)
                // Legacy full-height saves can have a stale nonzero top offset.
                // A normal frame recorded on a larger desktop must survive clamping.
                if custom == nil, protectsUserFrame, saved["visibleHeight"] == nil {
                    policy.recoverExpandedHeight(in: screen.visibleFrame)
                }
            }
        } else if let legacy = prefs.string(forKey: "NSWindow Frame " + policy.identity) {
            let values = legacy.split(separator: " ").prefix(4).compactMap { Double($0) }
            if values.count == 4, values.allSatisfy(\.isFinite), values[2] > 0, values[3] > 0 {
                let rect = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
                if let match = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) })
                {
                    screen = match
                    point = CGPoint(x: rect.minX, y: rect.maxY)
                }
            }
        }
        fit(screen, topLeft: point)
    }

    private func fit(_ screen: NSScreen, topLeft: CGPoint?, preferred: CGSize? = nil) {
        guard let window else { return }
        applying = true
        defer { applying = false }
        let area = screen.visibleFrame
        window.minSize =
            custom?.minimum(in: area)
            ?? CGSize(
                width: min(area.width, policy.minimum.width),
                height: min(area.height, policy.minimum.height))
        if custom != nil { displayAreas = NSScreen.screens.map(\.visibleFrame) }
        let size = preferred ?? custom?.frame(in: area, defaults: .standard).size ?? fixedSize
        let target = policy.frame(in: area, topLeft: topLeft, preferred: size)
        if window.frame != target { window.setFrame(target, display: false) }
        lastFit = window.frame
    }
}

extension NSWindow {
    public func nhRestorePlacement(
        _ identity: String, minimum: CGSize = .zero, origin: NSScreen? = nil, protectsUserFrame: Bool = false,
        custom: (any NHWindowSizePolicy)? = nil
    ) {
        guard let screen = origin ?? NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if let existing = objc_getAssociatedObject(self, &WindowPlacement.association) as? WindowPlacement {
            if existing.policy.identity == identity || custom == nil {
                if !isVisible { existing.restore(screen) }
                return
            }
            NotificationCenter.default.removeObserver(existing)
        }
        let placement = WindowPlacement(
            self, identity: identity, minimum: minimum, protectsUserFrame: protectsUserFrame, custom: custom)
        objc_setAssociatedObject(self, &WindowPlacement.association, placement, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        placement.restore(screen)
    }
}
