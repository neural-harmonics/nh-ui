import SwiftUI

public struct NHSetupFormRow<Content: View>: View {
    public init(title: String, labelWidth: CGFloat = 100, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.labelWidth = labelWidth
        self.content = content
    }
    let title: String
    var labelWidth: CGFloat = 100
    @ViewBuilder let content: () -> Content

    public var body: some View {
        HStack(spacing: 12) {
            Text(title).frame(width: labelWidth, alignment: .leading)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
