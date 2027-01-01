import NHContentUI
import NHUI
import SwiftUI
import TerminalKit

public enum NHTerminalAgentPresentation {
    public static func style(palette: NHPalette, points: CGFloat = 13) -> TerminalAgentStyle {
        var result = TerminalAgentStyle()
        result.reading = palette.reading
        result.field = palette.field
        result.accent = palette.accent
        result.rim = palette.rim
        result.font = .system(size: points)
        result.reply = { AnyView(NHTerminalReply($0, points: points)) }
        result.userMessage = {
            AnyView(
                Text(verbatim: $0).font(.system(size: points))
                    .textSelection(.enabled).modifier(NHUserMessageStyle()))
        }
        result.working = { AnyView(NHStatusLabel(title: "Working…", tint: palette.accent, active: true)) }
        return result
    }
}

public struct NHProviderPicker: View {
    @ObservedObject private var agent: TerminalAgent
    public init(agent: TerminalAgent) { self.agent = agent }
    public var body: some View {
        Picker("Provider", selection: $agent.provider) {
            ForEach(agent.providerChoices, id: \.self) { Text($0).tag($0) }
        }
    }
}
