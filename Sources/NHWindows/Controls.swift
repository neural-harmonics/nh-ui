import Combine
import NHUI
import SwiftUI

public struct NHToolbarButton: View {
    public init(title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.action = action
    }
    let title: String
    let symbol: String
    var selected = false
    let action: () -> Void
    private var appearance = NHAppearanceSettings()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    public var body: some View {
        let palette = appearance.palette
        Button(action: action) {
            Image(systemName: symbol).symbolRenderingMode(.monochrome)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? palette.surface : palette.accent)
                .frame(width: 32, height: 26)
                .background(
                    selected ? palette.accent : (hovering ? palette.elevated : palette.field),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .accessibilityLabel(title)
        .help(title)
        #if DEBUG
            .background(NHActionMarker(identifier: "drawer-toolbar-" + symbol))
        #endif
    }
}

public struct NHWindowActions: View {
    private weak var window: NSWindow?
    @State private var zoomed = false

    public init(window: NSWindow?) { self.window = window }

    // Title-bar double clicks and manual resizing can change Zoom independently of the button.
    private var frameChanges: some Publisher<Notification, Never> {
        let center = NotificationCenter.default
        return center.publisher(for: NSWindow.didResizeNotification)
            .merge(with: center.publisher(for: NSWindow.didMoveNotification),
                   center.publisher(for: NSWindow.didChangeScreenNotification))
            .filter { [weak window] in ($0.object as? NSWindow) === window }
            .receive(on: RunLoop.main)
    }

    public var body: some View {
        HStack(spacing: 4) {
            NHToolbarButton(title: "Minimize", symbol: "minus") { window?.performMiniaturize(nil) }
            NHToolbarButton(
                title: zoomed ? "Restore window" : "Expand window",
                symbol: zoomed ? "arrow.up.right.and.arrow.down.left" : "arrow.down.left.and.arrow.up.right"
            ) { window?.performZoom(nil) }
            NHToolbarButton(title: "Close", symbol: "xmark") { window?.performClose(nil) }
        }
        .onChange(of: window.map(ObjectIdentifier.init), initial: true) {
            zoomed = window?.isZoomed == true
        }
        .onReceive(frameChanges) { _ in zoomed = window?.isZoomed == true }
    }
}
