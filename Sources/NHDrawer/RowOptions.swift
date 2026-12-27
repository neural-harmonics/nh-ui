import NHUI
import SwiftUI

public struct NHRowOptionsButton: View {
    private let scope: String
    private var rows = NHDrawerRows()
    private var appearance = NHAppearanceSettings()
    public init(scope: String) { self.scope = scope }
    @State private var rowOptions = false
    public var body: some View {
        Button {
            rowOptions.toggle()
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet")
                    Text("Rows · \(Int(rows.height)) pt").monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption2)
                }.fixedSize().padding(.horizontal, 8)
                Image(systemName: "list.bullet").frame(width: 32)
            }.frame(height: 26).foregroundStyle(appearance.palette.accent)
                .background(appearance.palette.field, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Row height and live previews")
            .accessibilityLabel("Rows").accessibilityValue("\(Int(rows.height)) points")
            #if DEBUG
                .background(NHActionMarker(identifier: "drawer-toolbar-list.bullet"))
            #endif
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
                }.padding(16).frame(width: 260).background(NHMaterialSurface(shape: Rectangle()))
                    .tint(appearance.palette.accent)
                    .environment(\.colorScheme, appearance.overrideScheme ?? appearance.systemScheme)
            }
    }
}
