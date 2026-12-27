import MarkdownUI
import SwiftUI

/// Terminal output cannot authorize file reads or network image requests.
public struct NHTerminalReply: View {
    let text: String
    let points: CGFloat
    public init(_ text: String, points: CGFloat = 13) {
        self.text = text
        self.points = points
    }

    private struct Placeholder: ImageProvider, InlineImageProvider {
        func makeImage(url: URL?) -> some View { Label("Image unavailable", systemImage: "photo") }
        func image(with url: URL, label: String) async throws -> Image { Image(systemName: "photo") }
    }

    public var body: some View {
        NHMarkdownBody(content: MarkdownContent(text), points: points, pictures: Placeholder()) {
            AnyView(NHReplyCode(code: $0, language: $1, points: $2))
        }
        .environment(
            \.openURL,
            OpenURLAction { url in
                ["https", "http"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
            })
    }
}
