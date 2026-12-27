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
    public init(window: NSWindow?) { self.window = window }
    public var body: some View {
        HStack(spacing: 4) {
            NHToolbarButton(title: "Minimize", symbol: "minus") { window?.performMiniaturize(nil) }
            NHToolbarButton(title: "Zoom", symbol: "arrow.up.right.and.arrow.down.left") { window?.performZoom(nil) }
            NHToolbarButton(title: "Close", symbol: "xmark") { window?.performClose(nil) }
        }
    }
}
