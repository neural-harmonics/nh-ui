import SwiftUI

public enum NHSurfaceTreatment: String, CaseIterable {
    case dark = "Dark"
    case glass = "Glass"
}

public enum NHTheme: String, CaseIterable {
    case graphite = "Graphite"
    case tide = "Tide"
    case ember = "Ember"
    case charcoal = "Charcoal"
}

public struct NHPalette {
    public init(theme: String, dark: Bool, increasedContrast: Bool) {
        self.theme = theme
        self.dark = dark
        self.increasedContrast = increasedContrast
    }
    public let theme: String
    public let dark: Bool
    public let increasedContrast: Bool

    private var selected: NHTheme { NHTheme(rawValue: theme) ?? .graphite }

    public var accent: Color {
        switch selected {
        case .charcoal:
            return dark ? Color(red: 0.235, green: 0.537, blue: 0.98) : Color(red: 0.02, green: 0.33, blue: 0.74)
        case .tide: return dark ? Color(red: 0.33, green: 0.84, blue: 0.79) : Color(red: 0.02, green: 0.40, blue: 0.39)
        case .ember: return dark ? Color(red: 1, green: 0.66, blue: 0.39) : Color(red: 0.61, green: 0.27, blue: 0.09)
        case .graphite:
            return dark ? Color(red: 0.647, green: 0.706, blue: 0.988) : Color(red: 0.25, green: 0.29, blue: 0.72)
        }
    }

    // Keep execution blue distinct from amber decisions, including in Ember.
    public var workflowRunning: Color {
        if increasedContrast { return dark ? .white : .black }
        return dark ? Color(red: 0.38, green: 0.78, blue: 1) : Color(red: 0.02, green: 0.31, blue: 0.65)
    }

    public var reading: Color {
        switch (selected, dark) {
        case (.charcoal, true): return Color(red: 0.173, green: 0.173, blue: 0.169)
        case (.charcoal, false): return Color(red: 0.962, green: 0.958, blue: 0.95)
        case (.tide, true): return Color(red: 0.07, green: 0.13, blue: 0.17)
        case (.tide, false): return Color(red: 0.90, green: 0.96, blue: 0.95)
        case (.ember, true): return Color(red: 0.15, green: 0.11, blue: 0.10)
        case (.ember, false): return Color(red: 0.98, green: 0.95, blue: 0.90)
        case (.graphite, _):
            return dark ? Color(red: 0.110, green: 0.118, blue: 0.137) : Color(red: 0.956, green: 0.96, blue: 0.975)
        }
    }

    public var field: Color { (dark ? Color.white : .black).opacity(increasedContrast ? 0.15 : 0.085) }
    public var rim: Color { (dark ? Color.white : .black).opacity(increasedContrast ? 0.55 : 0.20) }
}

public enum NHDragBarStyle: String, CaseIterable {
    case standard = "Standard"
    case mini = "Mini"

    public var height: CGFloat { self == .mini ? 32 : 46 }
}

public struct NHAppearanceSettings: DynamicProperty {
    public init() {}
    @AppStorage("dragBarStyle") public var dragBar = NHDragBarStyle.standard
    @AppStorage("theme") public var selectedTheme = NHTheme.graphite
    public var theme: String { selectedTheme.rawValue }
    @AppStorage("mode") public var mode = "System"
    @AppStorage("surfaceTreatment") public var treatment = NHSurfaceTreatment.dark
    @Environment(\.colorScheme) public var systemScheme
    @Environment(\.colorSchemeContrast) public var contrast
    @Environment(\.accessibilityReduceTransparency) public var reduceTransparency

    public var overrideScheme: ColorScheme? { mode == "System" ? nil : mode == "Light" ? .light : .dark }
    public var palette: NHPalette { palette(for: theme) }
    public func palette(for name: String) -> NHPalette {
        NHPalette(
            theme: name, dark: (overrideScheme ?? systemScheme) == .dark, increasedContrast: contrast == .increased)
    }
}

/// Supply the mask directly to AppKit so the WindowServer can blur the
/// desktop inside a nonrectangular window, including the drawer's bridge.
private struct DesktopBlur<S: Shape>: NSViewRepresentable {
    public let dark: Bool
    public let shape: S

    public func makeNSView(context: Context) -> MaskedEffect {
        let view = MaskedEffect()
        view.blendingMode = .behindWindow
        view.material = .popover
        view.state = .active
        view.alphaValue = 0.74
        return view
    }
    public func updateNSView(_ view: MaskedEffect, context: Context) {
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.outline = { shape.path(in: $0).cgPath }
        view.updateMask()
    }

    final class MaskedEffect: NSVisualEffectView {
        var outline: ((CGRect) -> CGPath)?
        private var previous: CGPath?
        private var previousSize = CGSize.zero
        override func layout() {
            super.layout()
            updateMask()
        }
        func updateMask() {
            guard bounds.width > 0, bounds.height > 0,
                let path = outline?(CGRect(origin: .zero, size: bounds.size)),
                path != previous || previousSize != bounds.size
            else { return }
            previous = path
            previousSize = bounds.size
            maskImage = NSImage(size: bounds.size, flipped: true) { _ in
                guard let cg = NSGraphicsContext.current?.cgContext else { return false }
                cg.addPath(path)
                cg.setFillColor(NSColor.white.cgColor)
                cg.fillPath()
                return true
            }
        }
    }
}

public struct NHMaterialSurface<S: Shape>: View {
    public let shape: S
    public init(shape: S) { self.shape = shape }
    private var appearance = NHAppearanceSettings()
    public var body: some View {
        let palette = appearance.palette
        let glass = appearance.treatment == .glass
        ZStack {
            if glass && !appearance.reduceTransparency {
                DesktopBlur(dark: palette.dark, shape: shape)
                shape.fill(palette.reading.opacity(palette.increasedContrast ? 0.72 : palette.dark ? 0.24 : 0.45))
            } else {
                shape.fill(palette.reading)
            }
            shape.fill(
                LinearGradient(
                    colors: [.white.opacity(glass ? 0.13 : 0.045), .clear], startPoint: .top, endPoint: .center))
        }
        .overlay {
            shape.stroke(palette.rim.opacity(glass ? 1 : 0.7), lineWidth: glass ? 1.4 : 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ThemeSample: View {
    public let name: String
    public let selected: Bool
    private var appearance = NHAppearanceSettings()
    public var body: some View {
        let palette = appearance.palette(for: name)
        HStack(spacing: 7) {
            Circle().fill(palette.accent).frame(width: 11, height: 11)
            Text(name).font(.callout.weight(.medium))
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(palette.accent)
            }
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .background(palette.reading, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(
                selected ? palette.accent : palette.rim, lineWidth: selected ? 2 : 1)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

public enum NHInterfaceMetrics {
    public static let cardRadius: CGFloat = 11
    public static let composerRadius: CGFloat = 14
    public static let inset: CGFloat = 12
    public static let heading = Font.system(size: 16, weight: .semibold)
    public static let metadata = Font.system(size: 12)
}

extension NHPalette {
    public var surface: Color {
        switch (selected, dark) {
        case (.graphite, true): return Color(red: 0.161, green: 0.173, blue: 0.204)
        case (.charcoal, true): return Color(red: 0.212, green: 0.208, blue: 0.208)
        case (.tide, true): return Color(red: 0.11, green: 0.19, blue: 0.23)
        case (.ember, true): return Color(red: 0.21, green: 0.16, blue: 0.14)
        case (_, false): return .white
        }
    }
    public var sidebar: Color { selected == .charcoal && dark ? Color(white: 0.157) : surface }
    public var selection: Color { accent.opacity(increasedContrast ? 0.32 : 0.18) }
    public var elevated: Color { dark ? Color(white: 0.95).opacity(0.13) : Color.black.opacity(0.08) }
    public var ready: Color {
        dark ? Color(red: 0.40, green: 0.79, blue: 0.61) : Color(red: 0.02, green: 0.39, blue: 0.24)
    }
    public var running: Color {
        dark ? Color(red: 0.50, green: 0.66, blue: 0.96) : Color(red: 0.08, green: 0.30, blue: 0.66)
    }
    public var attention: Color {
        dark ? Color(red: 0.90, green: 0.72, blue: 0.42) : Color(red: 0.54, green: 0.30, blue: 0.01)
    }
}

public struct NHStatusPresentation {
    public let label: String
    public let symbol: String
    public let color: Color

    public init(_ status: String, palette: NHPalette) {
        switch status {
        case "Ready": (label, symbol, color) = (status, "checkmark.circle.fill", palette.ready)
        case "Working", "Running": (label, symbol, color) = (status, "waveform", palette.running)
        case "Connecting": (label, symbol, color) = (status, "ellipsis.circle", palette.running)
        case "Needs input": (label, symbol, color) = ("Approval required", "hand.raised.fill", palette.attention)
        case "Interrupted": (label, symbol, color) = (status, "bolt.slash.fill", palette.attention)
        case "Finished": (label, symbol, color) = (status, "checkmark.circle", palette.ready)
        default: (label, symbol, color) = (status.isEmpty ? "Unknown" : status, "circle", .secondary)
        }
    }
}

extension NHPalette {
    public var dialogField: Color { dark ? .white.opacity(increasedContrast ? 0.14 : 0.055) : reading }
}

public struct NHSetupField: ViewModifier {
    public init(focused: Bool = false, compact: Bool = false) {
        self.focused = focused
        self.compact = compact
    }
    public var focused = false
    public var compact = false
    private var appearance = NHAppearanceSettings()

    public func body(content: Content) -> some View {
        let palette = appearance.palette
        let shape = RoundedRectangle(cornerRadius: compact ? 6 : 9)
        content
            .padding(.horizontal, compact ? 9 : 12)
            .frame(maxWidth: .infinity, minHeight: compact ? 27 : 36, alignment: .leading)
            .background(palette.dialogField, in: shape)
            .overlay {
                shape.strokeBorder(focused ? palette.accent : palette.rim, lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }
}

public struct NHAppearanceControls: View {
    @Binding private var mode: String
    private var appearance = NHAppearanceSettings()
    public init(mode: Binding<String>) { _mode = mode }
    public var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Text("Theme").frame(width: 76, alignment: .leading)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112))]) {
                    ForEach(NHTheme.allCases, id: \.self) { theme in
                        Button {
                            appearance.selectedTheme = theme
                        } label: {
                            ThemeSample(name: theme.rawValue, selected: appearance.selectedTheme == theme)
                        }.buttonStyle(.plain)
                    }
                }
            }
            GridRow {
                Text("Material").frame(width: 76, alignment: .leading)
                Picker("Material", selection: appearance.$treatment) {
                    ForEach(NHSurfaceTreatment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text("Drag bar").frame(width: 76, alignment: .leading)
                Picker("Drag bar", selection: appearance.$dragBar) {
                    ForEach(NHDragBarStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text("Color mode").frame(width: 76, alignment: .leading)
                Picker("Color mode", selection: $mode) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
        }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
    }
}
