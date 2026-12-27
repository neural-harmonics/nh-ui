import SwiftUI

public struct NHTerminalFontPicker: View {
    public init(family: Binding<String>) { _family = family }
    @Binding var family: String
    public var body: some View {
        let families = NSFontManager.shared.availableFontFamilies.sorted()
        let unavailable = !family.isEmpty && !families.contains(family)
        Picker("Font family", selection: $family) {
            Text("System monospaced").tag("")
            if unavailable { Text(family + " (unavailable)").tag(family) }
            ForEach(families, id: \.self) { name in Text(name).tag(name) }
        }
    }
}

public struct NHTerminalEditorFields<Preview: View, Fields: View>: View {
    let width: CGFloat
    let busy: Bool
    let preview: Preview
    let fields: () -> Fields

    public init(width: CGFloat, busy: Bool = false, preview: Preview, @ViewBuilder fields: @escaping () -> Fields) {
        self.width = width
        self.busy = busy
        self.preview = preview
        self.fields = fields
    }

    public var body: some View {
        let wide = width >= 900
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    fields()
                    if !wide { preview.frame(height: 375) }
                }.padding(3).padding(.trailing, 10).disabled(busy)
            }.scrollBounceBehavior(.basedOnSize)
            if wide { preview.frame(width: min(540, max(290, width * 0.48 - 140))) }
        }.padding(.vertical, 8)
    }
}
