import NHUI
import SwiftUI
import TerminalKit

/// The host resolves the current session and owns the launch action.
public enum NHTerminalShelfStatus: View {
    case start(layout: Bool, action: () -> Void)
    case shell(String)
    case layout(running: Int, total: Int)
    case agent(TerminalAgent.Activity)

    public var body: some View {
        switch self {
        case .start(let layout, let action):
            Button(layout ? "Start All" : "Start", action: action)
                .buttonStyle(.link).help("Start in background")
        case .shell(let status):
            Text(status).font(.caption)
        case .layout(let running, let total):
            Text("\(running)/\(total) running").monospacedDigit()
        case .agent(let activity):
            NHStatusLabel(
                title: activity.rawValue, tint: activity == .paused ? .secondary : .accentColor,
                active: activity == .working
            )
            .accessibilityLabel("Terminal Agent, " + activity.rawValue)
            .help("Terminal Agent · " + activity.rawValue)
        }
    }
}
