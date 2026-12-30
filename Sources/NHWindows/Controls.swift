import Combine
import NHUI
import SwiftUI

public struct NHToolbarButton: View {
    public init(title: String, symbol: String, selected: Bool = false, identifier: String? = nil,
                action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.identifier = identifier
        self.action = action
    }
    let title: String
    let symbol: String
    var selected = false
    let identifier: String?
    @Environment(\.nhKeyboardNavigation) private var navigation
    @FocusState private var focused: Bool
    let action: () -> Void

    public var body: some View {
        HStack(spacing: 4) {
            if symbol == "xmark" { NHToolbarDivider() }
            Button(action: action) {
                NHToolbarIcon(symbol, selected: selected || symbol == "pin.fill")
            }
            .buttonStyle(.plain)
            .focused($focused)
            .focusEffectDisabled(navigation != nil)
            .overlay {
                // Native key-view rings can outlive the pointer event that ended navigation.
                if navigation == true && focused {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .accessibilityLabel(title)
            .help(title)
            .accessibilityIdentifier(identifier ?? "drawer-toolbar-" + symbol)
            #if DEBUG
                .background(NHActionMarker(identifier: identifier ?? "drawer-toolbar-" + symbol))
            #endif
        }
    }
}

/// A menu label and a button share the same hit area and hover treatment.
public struct NHToolbarIcon: View {
    private let symbol: String?
    private let appIcon: NSImage?
    private let selected: Bool
    private var appearance = NHAppearanceSettings()
    @Environment(\.nhDragBarStyle) private var dragBarStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    public init(_ symbol: String, selected: Bool = false) {
        self.symbol = symbol
        appIcon = nil
        self.selected = selected
    }

    public init(appIcon: NSImage) {
        symbol = nil
        self.appIcon = appIcon
        selected = false
    }

    private var symbolSize: CGFloat {
        if symbol == "xmark" { return dragBarStyle == .mini ? 11 : 12 }
        return dragBarStyle == .mini ? 12 : 14
    }

    public var body: some View {
        let palette = appearance.palette
        let neutral = palette.dark ? Color.white : Color.black
        return Group {
            if let appIcon {
                let size: CGFloat = dragBarStyle == .mini ? 14 : 16
                Image(nsImage: appIcon).resizable().frame(width: size, height: size)
            } else if let symbol {
                Image(systemName: symbol).symbolRenderingMode(.monochrome)
            }
        }
            .font(.system(size: symbolSize, weight: .medium))
            .foregroundStyle(selected ? palette.accent : neutral.opacity(hovering || palette.increasedContrast ? 1 : 0.78))
            .frame(width: 32, height: 26)
            .background(
                selected ? palette.selection : (hovering ? palette.elevated : Color.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
    }
}

public struct NHToolbarDivider: View {
    public init() {}
    private var appearance = NHAppearanceSettings()

    public var body: some View {
        Rectangle().fill(appearance.palette.rim)
            .frame(width: 1, height: 18)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

public struct NHWindowActions: View {
    private weak var window: NSWindow?
    private let closeSettings: (() -> Void)?
    @State private var zoomed = false

    public init(window: NSWindow?) {
        self.window = window
        closeSettings = nil
    }

    init(window: NSWindow?, closeSettings: @escaping () -> Void) {
        self.window = window
        self.closeSettings = closeSettings
    }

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
            if closeSettings == nil { NHToolbarDivider() }
            NHToolbarButton(title: "Minimize", symbol: "minus") {
                guard let window else { return }
                if window.styleMask.contains(.titled) { window.performMiniaturize(nil) }
                else { window.miniaturize(nil) }
            }
            NHToolbarButton(
                title: zoomed ? "Restore window" : "Expand window",
                symbol: zoomed ? "arrow.up.right.and.arrow.down.left" : "arrow.down.left.and.arrow.up.right"
            ) { window?.nhToggleZoom() }
            if let closeSettings {
                NHToolbarButton(title: "Close", symbol: "xmark", action: closeSettings)
                    .keyboardShortcut(.cancelAction)
            } else {
                NHToolbarButton(title: "Close", symbol: "xmark") { window?.performClose(nil) }
            }
        }
        .onChange(of: window.map(ObjectIdentifier.init), initial: true) {
            zoomed = window?.isZoomed == true
        }
        .onReceive(frameChanges) { _ in zoomed = window?.isZoomed == true }
    }
}
