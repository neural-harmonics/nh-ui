import SwiftUI

public enum NHResourceColor: String, Codable, CaseIterable {
    case mint, blue, purple, orange, pink, yellow, red, green
}

extension NHResourceColor {
    public var swatch: NSColor {
        switch self {
        case .mint: .systemMint
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .orange: .systemOrange
        case .pink: .systemPink
        case .yellow: .systemYellow
        case .red: .systemRed
        case .green: .systemGreen
        }
    }
}

public func nhTerminalTint(_ hex: String?, fallback: NHResourceColor) -> SwiftUI.Color {
    guard let hex, hex.count == 6, let rgb = UInt32(hex, radix: 16) else { return Color(nsColor: fallback.swatch) }
    return Color(
        .sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
}

package func nhResourceHex(_ color: Color) -> String? {
    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
    return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
        String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded()))
    }.joined()
}

public struct NHResourceSwatches: View {
    public init(preset: Binding<NHResourceColor>, custom: Binding<String?>) {
        _preset = preset
        _custom = custom
    }
    @Binding var preset: NHResourceColor
    @Binding var custom: String?
    private func dot(_ color: SwiftUI.Color, selected: Bool) -> some View {
        Circle().fill(color).frame(width: 22, height: 22)
            .overlay {
                if selected {
                    Circle().stroke(Color.primary, lineWidth: 1.5).padding(-3)
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white).shadow(
                        color: .black, radius: 1)
                }
            }
    }
    public var body: some View {
        HStack(spacing: 10) {
            ForEach(NHResourceColor.allCases, id: \.self) { value in
                let selected = custom == nil && preset == value
                Button {
                    preset = value
                    custom = nil
                } label: {
                    dot(Color(nsColor: value.swatch), selected: selected)
                }.buttonStyle(.plain).help(value.rawValue.capitalized)
                    .accessibilityLabel(value.rawValue.capitalized)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            let tint = nhTerminalTint(custom, fallback: preset)
            ColorPicker(
                selection: Binding(
                    get: { tint },
                    set: { value in
                        if let hex = nhResourceHex(value) { custom = hex }
                    }), supportsOpacity: false
            ) {
                HStack {
                    if custom != nil { dot(tint, selected: true) } else { Image(systemName: "plus.circle") }
                    Text("Custom…")
                }
            }.fixedSize().accessibilityLabel("Custom color")
        }.padding(.vertical, 4)
    }
}
