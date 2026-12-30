import NHUI
import NHWindows
import SwiftUI

public struct NHRowOptionsButton: View {
    private let scope: String
    private var rows = NHDrawerRows()
    private var appearance = NHAppearanceSettings()
    public init(scope: String) { self.scope = scope }
    @State private var rowOptions = false
    public var body: some View {
        HStack(spacing: 4) {
            NHToolbarButton(title: "Rows", symbol: "list.bullet", selected: rowOptions) {
                rowOptions.toggle()
            }
            .help("Row height and live previews")
            .accessibilityValue("\(Int(rows.height)) points")
            .popover(isPresented: $rowOptions, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Rows").font(.headline)
                    HStack {
                        Text("Row height")
                        Spacer()
                        Text("\(Int(rows.height)) pt").monospacedDigit()
                    }
                    Slider(value: rows.$points, in: NHDrawerRows.range)
                        .accessibilityLabel("Row height").accessibilityValue("\(Int(rows.height)) points")
                    HStack {
                        Text("32 pt")
                        Spacer()
                        Text("92 pt")
                    }.font(.caption).foregroundStyle(.secondary)
                    Toggle("Live previews", isOn: rows.$previews).toggleStyle(.switch)
                    Text(scope).font(.caption).foregroundStyle(.secondary)
                }.nhWindowFocus(neutral: true).padding(16).frame(width: 260).background(NHMaterialSurface(shape: Rectangle()))
                    .tint(appearance.palette.accent)
                    .environment(\.colorScheme, appearance.overrideScheme ?? appearance.systemScheme)
            }
            NHToolbarDivider()
        }
    }
}
