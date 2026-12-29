import NHUI
import SwiftUI

private struct DragBarStyleKey: EnvironmentKey {
    static let defaultValue: NHDragBarStyle? = nil
}

extension EnvironmentValues {
    public var nhDragBarStyle: NHDragBarStyle? {
        get { self[DragBarStyleKey.self] }
        set { self[DragBarStyleKey.self] = newValue }
    }
}

public struct NHBarHeight: ViewModifier {
    public init(embedded: Bool = false) { self.embedded = embedded }
    var embedded = false
    private var appearance = NHAppearanceSettings()
    public func body(content: Content) -> some View {
        let style = embedded ? NHDragBarStyle.standard : appearance.dragBar
        content
            .environment(\.nhDragBarStyle, style)
            .frame(minHeight: embedded ? 37 : style.height)
    }
}

/// Match the Zoom button directly. Forwarding to the title bar can re-enter mouseDown.
public struct NHWindowDragRegion: NSViewRepresentable {
    private let reset: (() -> Void)?
    public init(reset: (() -> Void)? = nil) { self.reset = reset }
    public func makeNSView(context: Context) -> DragView { DragView() }
    public func updateNSView(_ nsView: DragView, context: Context) { nsView.reset = reset }
    public final class DragView: NSView {
        fileprivate var reset: (() -> Void)?
        private var panelAnchor: NSPoint?
        public override var mouseDownCanMoveWindow: Bool { window?.styleMask.contains(.titled) == true }
        public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        public override func mouseDragged(with event: NSEvent) {
            guard let panelAnchor, let window else { return }
            let pointer = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(NSPoint(x: pointer.x - panelAnchor.x, y: pointer.y - panelAnchor.y))
        }
        public override func mouseUp(with event: NSEvent) { panelAnchor = nil }
        public override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2, let reset {
                reset()
                return
            }
            // Borderless utility panels can keep receiving drag events after performDrag returns.
            if !window.styleMask.contains(.titled) {
                panelAnchor = event.locationInWindow
            } else if event.clickCount == 2 {
                if window.styleMask.contains(.resizable) { window.performZoom(nil) }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

extension View {
    public func nhBarSurface() -> some View {
        background(NHMaterialSurface(shape: Rectangle()))
    }

    /// Keep the drag target behind interactive content and the divider out of hit testing.
    public func nhDragBar(inset: CGFloat = 12, reset: (() -> Void)? = nil) -> some View {
        padding(.horizontal, inset)
            .modifier(NHBarHeight())
            .background(NHWindowDragRegion(reset: reset))
            .nhBarSurface()
    }
}

/// Integrate a SwiftUI Settings scene with the same title bar as detached resources.
public struct NHSettingsWindow<Content: View>: View {
    let title: String
    let identity: String
    let content: Content
    @State private var owner: Owner?

    private final class Owner {
        weak var window: NSWindow?
        init(_ window: NSWindow) { self.window = window }
    }

    public init(title: String, identity: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.identity = identity
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer()
                NHWindowActions(window: owner?.window)
            }.nhDragBar()
            content
        }
        .background(NHMaterialSurface(shape: Rectangle()))
        .overlay(alignment: .bottomTrailing) { NHResizeHandle().frame(width: 22, height: 22).padding(7) }
        .ignoresSafeArea(.container, edges: .top)
        .background(
            Anchor { window in
                guard owner?.window !== window else { return }
                window.styleMask.formUnion([.fullSizeContentView, .resizable, .miniaturizable])
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
                for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    window.standardWindowButton(button)?.isHidden = true
                }
                window.nhRestorePlacement(
                    identity, minimum: CGSize(width: 520, height: 470), protectsUserFrame: true)
                owner = Owner(window)
            })
    }

    private struct Anchor: NSViewRepresentable {
        let attach: (NSWindow) -> Void
        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ view: NSView, context: Context) {
            DispatchQueue.main.async { if let window = view.window { attach(window) } }
        }
    }
}
