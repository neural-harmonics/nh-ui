import SwiftUI

public enum NHConversationStyle: String, CaseIterable {
    case tinted = "Tinted message"
    case line = "Accent line"
}

public struct NHUserMessageStyle: ViewModifier {
    public init(tint: Color? = nil) { self.tint = tint }
    var tint: Color? = nil
    @AppStorage("conversationStyle") private var style = NHConversationStyle.tinted
    private var appearance = NHAppearanceSettings()

    public func body(content: Content) -> some View {
        let palette = appearance.palette
        let accent = tint ?? palette.accent
        content
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, style == .tinted ? 9 : 4)
            .background(alignment: .leading) {
                switch style {
                case .tinted:
                    RoundedRectangle(cornerRadius: 10)
                        .fill(accent.opacity(palette.increasedContrast ? 0.24 : 0.14))
                case .line:
                    Capsule().fill(accent).frame(width: 3)
                }
            }
    }
}

public struct NHStatusLabel: View {
    public init(title: String, tint: Color = .secondary, active: Bool = false) {
        self.title = title
        self.tint = tint
        self.active = active
    }
    let title: String
    var tint: Color = .secondary
    var active = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.fill").font(.system(size: 7))
                .symbolEffect(.pulse, options: .repeating, isActive: active && !reduced)
            Text(title).font(.caption.weight(.medium))
        }.foregroundStyle(tint).accessibilityElement(children: .combine)
    }
}
