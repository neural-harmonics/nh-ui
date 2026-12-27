import SwiftUI

public let nhHoverPreviewLimit = NSSize(width: 360, height: 260)

public func nhPreviewPopupFrame(beside rect: NSRect, in screen: NSRect, aspectRatio: CGFloat? = nil) -> NSRect? {
    let left = rect.minX - screen.minX - 8
    let right = screen.maxX - rect.maxX - 8
    var w = floor(min(nhHoverPreviewLimit.width, max(left, right)))
    guard w > 0 else { return nil }
    var h = min(screen.height, nhHoverPreviewLimit.height)
    if let ratio = aspectRatio, ratio > 0 {
        if w > h * ratio {
            w = max(1, round(h * ratio))
        } else {
            h = max(1, round(w / ratio))
        }
    }
    return NSRect(
        x: right >= left ? rect.maxX + 8 : rect.minX - w - 8,
        y: max(screen.minY, min(round(rect.midY - h / 2), screen.maxY - h)), width: w, height: h)
}

/// A preview must never take focus or intercept a click intended for a row.
public final class NHPreviewPanel: NSPanel {
    public init(frame: NSRect, identifier: NSUserInterfaceItemIdentifier?) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.identifier = identifier
        ignoresMouseEvents = true
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
    }
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

public struct NHHoverPreview<Content: View>: View {
    @Environment(\.previewOnDemand) private var onDemand
    let content: () -> Content
    public init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    public var body: some View {
        ZStack {
            if !onDemand { content().allowsHitTesting(false) }
            HoverAnchor(content: { AnyView(content()) }, onDemand: onDemand)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel("Live preview").accessibilityHidden(onDemand)
    }
}

private struct HoverAnchor: NSViewRepresentable {
    let content: () -> AnyView
    let onDemand: Bool
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        view.source = content
        view.onDemand = onDemand
        if let host = view.popup?.contentView as? NSHostingView<AnyView> { host.rootView = content() }
    }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.dismiss() }

    final class Anchor: NSView {
        var popup: NHPreviewPanel?
        var source: (() -> AnyView)?
        var onDemand = false
        private var pending: Task<Void, Never>?
        private var tracking: NSTrackingArea?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self)
            addTrackingArea(area)
            tracking = area
        }
        override func mouseEntered(with event: NSEvent) {
            pending?.cancel()
            pending = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
                self?.present()
            }
        }
        override func mouseExited(with event: NSEvent) { dismiss() }
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            dismiss()
            super.viewWillMove(toWindow: newWindow)
        }
        @objc func dismiss() {
            pending?.cancel()
            pending = nil
            NotificationCenter.default.removeObserver(self)
            guard let popup else { return }
            popup.parent?.removeChildWindow(popup)
            popup.orderOut(nil)
            popup.contentView = nil
            self.popup = nil
        }
        private func present() {
            let point = NSEvent.mouseLocation
            guard popup == nil, let window, window.isVisible, window.attachedSheet == nil,
                let screen = window.screen, let source, !isHiddenOrHasHiddenAncestor,
                NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window.windowNumber,
                visibleRect.contains(convert(window.convertPoint(fromScreen: point), from: nil))
            else { return }
            var rect = window.convertToScreen(convert(visibleRect, to: nil))
            if onDemand { rect.size.width = min(rect.width, 32) }
            guard let frame = nhPreviewPopupFrame(beside: rect, in: screen.visibleFrame) else { return }
            let panel = NHPreviewPanel(frame: frame, identifier: .init("terminal-hover"))
            let host = NSHostingView(rootView: source())
            host.sizingOptions = []
            host.frame = NSRect(origin: .zero, size: frame.size)
            panel.contentView = host
            popup = panel
            window.addChildWindow(panel, ordered: .above)
            if let clip = enclosingScrollView?.contentView {
                clip.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self, selector: #selector(dismiss), name: NSView.boundsDidChangeNotification, object: clip)
            }
            for name in [
                NSWindow.willCloseNotification, NSWindow.didResignKeyNotification, NSWindow.didResizeNotification,
                NSWindow.willBeginSheetNotification,
            ] {
                NotificationCenter.default.addObserver(self, selector: #selector(dismiss), name: name, object: window)
            }
        }
    }
}
