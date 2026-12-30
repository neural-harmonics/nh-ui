import Combine
import SwiftUI

/// Clear AppKit's automatic first responder once per opening, after hosted views mount.
@MainActor public final class NHOpeningFocus: NSObject {
    private weak var window: NSWindow?
    private var inputMonitor: Any?
    private var opening = 0

    public func begin(in window: NSWindow) {
        cancel()
        guard window.attachedSheet == nil else { return }
        self.window = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: window)
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.willBeginSheetNotification] {
            center.addObserver(self, selector: #selector(cancel), name: name, object: window)
        }
        inputMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self, weak window] event in
            if let window, event.window === window { self?.cancel() }
            return event
        }
        if window.isKeyWindow { becameKey() }
        else { window.makeFirstResponder(nil) }
    }

    @objc public func cancel() {
        opening += 1
        NotificationCenter.default.removeObserver(self)
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
        inputMonitor = nil
        window = nil
    }

    @objc private func becameKey() {
        guard let window else { return }
        // A reopened window can still have its previous shell or editor as first responder.
        window.makeFirstResponder(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        let current = opening
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, self.opening == current else { return }
            self.cancel()
            guard let window, window.isVisible, window.isKeyWindow, window.attachedSheet == nil else { return }
            if window.firstResponder !== window { window.makeFirstResponder(nil) }
        }
    }
}

/// Shell and other input surfaces which handle Tab as data, not key-view traversal.
public protocol NHConsumesTab: AnyObject {}

/// One navigation mode per AppKit window. Keep responder ownership independent
/// so hiding a ring never resigns a field editor or interrupts a running shell.
@MainActor public final class NHWindowFocusController: NSObject, ObservableObject {
    private static var key: UInt8 = 0
    @Published public private(set) var navigating = false
    private weak var window: NSWindow?
    private var monitor: Any?
    private let opening = NHOpeningFocus()
    private var neutral = false
    private var inputGeneration = 0
    private var reopening = false

    public static func forWindow(_ window: NSWindow) -> NHWindowFocusController {
        if let existing = objc_getAssociatedObject(window, &key) as? NHWindowFocusController {
            return existing
        }
        let controller = NHWindowFocusController()
        objc_setAssociatedObject(window, &key, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        controller.window = window
        let center = NotificationCenter.default
        for name in [NSWindow.willCloseNotification, NSWindow.willMiniaturizeNotification] {
            center.addObserver(controller, selector: #selector(dismissed), name: name, object: window)
        }
        center.addObserver(controller, selector: #selector(restore), name: NSWindow.didBecomeKeyNotification, object: window)
        controller.monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak controller] event in
            controller?.observe(event) == true ? nil : event
        }
        return controller
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    public static func reset(in window: NSWindow) {
        (objc_getAssociatedObject(window, &key) as? NHWindowFocusController)?.dismissed()
    }

    @objc private func dismissed() {
        reopening = true
        clearNavigation()
    }

    private func clearNavigation() {
        inputGeneration += 1
        opening.cancel()
        if navigating { navigating = false }
    }

    @objc private func restore() {
        guard reopening else { return }
        reopening = false
        if neutral, let window { opening.begin(in: window) }
    }

    fileprivate func startNeutral() {
        guard !neutral else { return }
        neutral = true
        if let window { opening.begin(in: window) }
    }

    /// Consume only the first traversal from the window itself.
    @discardableResult func observe(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, window.attachedSheet == nil else { return false }
        inputGeneration += 1
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            clearNavigation()
        case .keyDown where event.keyCode == 48:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  !(window.firstResponder is NHConsumesTab),
                  (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
            opening.cancel()
            let starting = !navigating
            if starting { navigating = true }
            // SwiftUI samples the focus effect when a key view is selected.
            // Allow the view update before entering the loop, exactly once.
            guard starting, window.firstResponder === window, window.isKeyWindow,
                  !NSWorkspace.shared.isVoiceOverEnabled else { return false }
            let generation = inputGeneration
            let backward = event.modifierFlags.contains(.shift)
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, self.inputGeneration == generation, let window,
                      window.isVisible, window.isKeyWindow, window.attachedSheet == nil,
                      window.firstResponder === window, let content = window.contentView else { return }
                content.layoutSubtreeIfNeeded()
                window.recalculateKeyViewLoop()
                if backward { window.selectKeyView(preceding: content) }
                else { window.selectKeyView(following: content) }
            }
            return true
        default: break
        }
        return false
    }
}

private struct FocusAnchor: NSViewRepresentable {
    let neutral: Bool
    @Binding var navigating: Bool

    final class Anchor: NSView {
        var neutral = false
        var changed: ((Bool) -> Void)?
        var observation: AnyCancellable?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard let window else { return }
            let controller = NHWindowFocusController.forWindow(window)
            if neutral { controller.startNeutral() }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.changed?(controller.navigating)
            }
            observation = controller.$navigating.dropFirst().sink { [weak self] value in
                self?.changed?(value)
            }
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.neutral = neutral
        view.changed = { navigating = $0 }
        return view
    }
    func updateNSView(_ view: Anchor, context: Context) {}
}

private struct KeyboardNavigationKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var nhKeyboardNavigation: Bool? {
        get { self[KeyboardNavigationKey.self] }
        set { self[KeyboardNavigationKey.self] = newValue }
    }
}

private struct WindowFocus: ViewModifier {
    let neutral: Bool
    @State private var navigating = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    func body(content: Content) -> some View {
        content
            .environment(\.nhKeyboardNavigation, voiceOver ? nil : navigating)
            .focusEffectDisabled(!navigating && !voiceOver)
            .background(FocusAnchor(neutral: neutral, navigating: $navigating))
    }
}

extension View {
    /// Apply at a presentation root. Editors start neutral, content windows
    /// and drawers keep their own explicit responder routing.
    public func nhWindowFocus(neutral: Bool = false) -> some View {
        modifier(WindowFocus(neutral: neutral))
    }
}
