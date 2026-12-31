import NHUI
import SwiftUI
import TerminalKit

public protocol NHTerminalOverrides {
    var integration: Bool? { get set }
    var themeOverride: String? { get set }
    var familyOverride: String? { get set }
    var pointsOverride: Int? { get set }
    var shapeOverride: TerminalProfile.Shape? { get set }
    var blinkOverride: Bool? { get set }
    var scrollbackOverride: Int? { get set }
    var blocksOverride: Bool? { get set }
}

extension NHTerminalOverrides {
    public var hasAppearanceOverrides: Bool {
        themeOverride != nil || familyOverride != nil || pointsOverride != nil || shapeOverride != nil
            || blinkOverride != nil || scrollbackOverride != nil || blocksOverride != nil
    }
    public mutating func resetAppearance() {
        themeOverride = nil
        familyOverride = nil
        pointsOverride = nil
        shapeOverride = nil
        blinkOverride = nil
        scrollbackOverride = nil
        blocksOverride = nil
    }

    /// Command blocks are a terminal-wide behavior. An explicit pane profile
    /// still owns all visual settings and supplies the fallback after reset.
    public func applyingOverrides(to base: TerminalProfile, explicitProfile: Bool = false) -> TerminalProfile {
        var result = base
        result.blocks = blocksOverride ?? base.blocks
        guard !explicitProfile else { return result }
        result.theme = themeOverride ?? base.theme
        result.family = familyOverride ?? base.family
        result.points = pointsOverride ?? base.points
        result.shape = shapeOverride ?? base.shape
        result.blink = blinkOverride ?? base.blink
        result.scrollback = scrollbackOverride ?? base.scrollback
        return result
    }
}

public struct NHTerminalStyleFields<Item: NHTerminalOverrides, ThemePicker: View>: View {
    @Binding var profile: TerminalProfile
    let item: Binding<Item>?
    let themePicker: (Binding<String>) -> ThemePicker

    public init(
        profile: Binding<TerminalProfile>, item: Binding<Item>?,
        @ViewBuilder themePicker: @escaping (Binding<String>) -> ThemePicker
    ) {
        _profile = profile
        self.item = item
        self.themePicker = themePicker
    }

    @AppStorage("terminalBlocks") private var blocks = false

    private func row<Value, Control: View>(
        _ title: String, _ key: String,
        _ path: WritableKeyPath<Item, Value?>, value: Binding<Value>,
        @ViewBuilder control: @escaping (Binding<Value>) -> Control
    ) -> some View {
        NHSetupFormRow(title: title, labelWidth: 126) {
            if let item {
                let override = item[dynamicMember: path]
                control(
                    Binding(get: { override.wrappedValue ?? value.wrappedValue }, set: { override.wrappedValue = $0 })
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Reset", systemImage: "arrow.counterclockwise") { override.wrappedValue = nil }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .accessibilityLabel("Reset " + title.lowercased() + " to profile")
                    .help("Reset " + title.lowercased() + " to profile")
                    .disabled(override.wrappedValue == nil)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "reset-terminal-" + key))
                    #endif
            } else {
                control(value).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    public var body: some View {
        row("Color theme", "theme", \.themeOverride, value: $profile.theme) { theme in
            themePicker(theme)
        }
        row("Font family", "family", \.familyOverride, value: $profile.family) { family in
            NHTerminalFontPicker(family: family).labelsHidden()
        }
        if !profile.family.isEmpty && !NSFontManager.shared.availableFontFamilies.contains(profile.family) {
            Text("Using System monospaced until the selected font is available.").font(.caption).foregroundStyle(
                .secondary)
        }
        row("Font size", "points", \.pointsOverride, value: $profile.points) { points in
            Stepper("\(points.wrappedValue) pt", value: points, in: 8...48).monospacedDigit()
        }
        row("Cursor shape", "shape", \.shapeOverride, value: $profile.shape) { shape in
            Picker("Cursor shape", selection: shape) {
                ForEach(TerminalProfile.Shape.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
        }
        row("Cursor blinking", "blink", \.blinkOverride, value: $profile.blink) { blink in
            Toggle("Blink cursor", isOn: blink).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        row("Scrollback", "scrollback", \.scrollbackOverride, value: $profile.scrollback) { lines in
            Stepper("\(lines.wrappedValue) lines", value: lines, in: 500...100_000, step: 500).monospacedDigit()
        }
        if let item {
            row("Command blocks", "blocks", \.blocksOverride, value: .constant(profile.blocks ?? blocks)) { enabled in
                Toggle("Show command blocks", isOn: enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "toggle-terminal-blocks"))
                    #endif
            }
            if item.wrappedValue.integration == false && (profile.blocks ?? blocks) {
                Text("Enable command tracking to show command blocks.").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            NHSetupFormRow(title: "Command blocks", labelWidth: 126) {
                Picker("Command blocks", selection: $profile.blocks) {
                    Text("Global").tag(Bool?.none)
                    Text("On").tag(Optional(true))
                    Text("Off").tag(Optional(false))
                }.labelsHidden().pickerStyle(.segmented)
            }
        }
    }
}
