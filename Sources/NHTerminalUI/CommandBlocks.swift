import SwiftUI
import TerminalKit

/// A sample shares the actual disclosure rows but has no shell or action target.
public struct NHCommandBlockList: View {
    public init(
        recent: [ShellActivity], expanded: Binding<Set<UUID>>, link: ShellConnection? = nil, maximum: CGFloat = 130
    ) {
        self.recent = recent
        _expanded = expanded
        self.link = link
        self.maximum = maximum
    }
    let recent: [ShellActivity]
    @Binding var expanded: Set<UUID>
    var link: ShellConnection?
    var maximum: CGFloat = 130
    @State private var height: CGFloat = 32
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(recent.reversed(), id: \.id) { result in
                    if let id = result.id {
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { expanded.contains(id) },
                                set: {
                                    if $0 { expanded.insert(id) } else { expanded.remove(id) }
                                })
                        ) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: result.output).textSelection(.enabled).font(
                                    .system(.caption, design: .monospaced))
                                HStack {
                                    Button("Explain") { link?.explain(result) }.disabled(
                                        link?.agent.running != false || link?.agent.paused == true)
                                    Button("Copy") {
                                        guard link != nil else { return }
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(
                                            result.command + "\n" + result.output, forType: .string)
                                    }
                                    Button("Run again") {
                                        guard let link, let view = link.view, link.promptReady, link.hasControl,
                                            let data = TerminalOperation(action: .execute, value: result.command).input
                                        else { return }
                                        link.send(source: view, data: Array(data)[...])
                                    }.disabled(
                                        link?.hasControl != true || link?.promptReady != true
                                            || link?.agent.running != false)
                                }.disabled(link == nil)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            HStack {
                                Image(systemName: result.code == 0 ? "checkmark.circle" : "xmark.circle")
                                    .foregroundStyle(result.code == 0 ? Color.green : Color.red)
                                    .help(result.code.map { "Command exited with status \($0)" } ?? "Exit status unavailable")
                                Text(result.command).lineLimit(1)
                                Spacer()
                                Text("Exit \(result.code ?? -1) · " + String(format: "%.2fs", result.elapsed ?? 0))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }.padding(.horizontal, 6)
                .background(
                    GeometryReader { geometry in
                        Color.clear.onChange(of: geometry.size.height, initial: true) { _, value in
                            height = min(130, max(24, ceil(value)))
                        }
                    })
        }.frame(height: min(maximum, height))
    }
}
