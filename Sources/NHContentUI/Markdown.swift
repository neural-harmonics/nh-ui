import MarkdownUI
import NHUI
import SwiftUI

/// Shared block layout for conversation rows, assignment previews, reports and files.
/// The caller supplies the resource scope and owns the vertical scroll position.
public struct NHMarkdownBody<Pictures: ImageProvider & InlineImageProvider>: View {
    private let codeBlock: (String, String?, CGFloat) -> AnyView

    public init(
        content: MarkdownContent, points: CGFloat, pictures: Pictures,
        highlight: NHHistoryHighlight? = nil, selected: UUID? = nil,
        codeBlock: @escaping (String, String?, CGFloat) -> AnyView
    ) {
        self.content = content
        self.points = points
        self.pictures = pictures
        self.highlight = highlight
        self.selected = selected
        self.codeBlock = codeBlock
    }
    let content: MarkdownContent
    let points: CGFloat
    let pictures: Pictures
    var highlight: NHHistoryHighlight?
    var selected: UUID?
    private var appearance = NHAppearanceSettings()

    private func heading(_ block: BlockConfiguration, _ scale: CGFloat) -> some View {
        block.label
            .markdownTextStyle {
                FontWeight(.semibold)
                FontSize(.em(scale))
            }
            .fixedSize(horizontal: false, vertical: true)
            .modifier(MarkdownMatch(content: block.content, highlight: highlight, selected: selected))
            .markdownMargin(top: .rem(1.5), bottom: .rem(1))
    }

    public var body: some View {
        let palette = appearance.palette
        let theme = Theme.basic
            .heading1 { heading($0, 2) }
            .heading2 { heading($0, 1.5) }
            .heading3 { heading($0, 1.17) }
            .heading4 { heading($0, 1) }
            .heading5 { heading($0, 0.83) }
            .heading6 { heading($0, 0.67) }
            .paragraph { block in
                block.label.fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.15))
                    .modifier(MarkdownMatch(content: block.content, highlight: highlight, selected: selected))
                    .markdownMargin(top: .zero, bottom: .em(1))
            }
            .codeBlock { block in
                codeBlock(block.content, block.language, points)
                    .modifier(
                        MarkdownMatch(content: nil, code: block.content, highlight: highlight, selected: selected)
                    )
                    .markdownMargin(top: 8, bottom: 10)
            }
            .tableCell { cell in
                cell.label
                    .markdownTextStyle { if cell.row == 0 { FontWeight(.semibold) } }
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.15))
                    .modifier(MarkdownMatch(content: cell.content, highlight: highlight, selected: selected))
                    .relativePadding(.horizontal, length: .em(0.72))
                    .relativePadding(.vertical, length: .em(0.35))
                    .frame(minWidth: points * 5, alignment: .leading)
            }
            .table { table in
                MarkdownTable(label: table.label)
                    .markdownTableBorderStyle(.init(color: palette.rim))
                    .markdownTableBackgroundStyle(.alternatingRows(.clear, palette.field))
                    .markdownMargin(top: 8, bottom: 10)
            }
        Markdown(content)
            .markdownTheme(theme)
            .markdownImageProvider(pictures)
            .markdownInlineImageProvider(pictures)
            .markdownTextStyle { FontSize(points) }
            .markdownTextStyle(\.link) { ForegroundColor(palette.accent) }
            .markdownTextStyle(\.code) {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.94))
                BackgroundColor(palette.field)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Ask the native Grid to fit the actual reading width. Only the minimum readable
/// column widths participate in the overflow decision, never unwrapped prose.
private struct MarkdownTable: View {
    let label: BlockConfiguration.Label
    var body: some View {
        ViewThatFits(in: .horizontal) {
            TableFit { label }
            ScrollView(.horizontal) {
                TableFit(overflow: true) { label }
            }
            #if DEBUG
                .background(NHActionMarker(identifier: "markdown-overflow"))
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if DEBUG
            .background(NHActionMarker(identifier: "markdown-table"))
        #endif
    }

    private struct TableFit: Layout {
        var overflow = false

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            // Leave breathing room for headers in a table that already needs scrolling.
            let width = overflow ? subviews[0].sizeThatFits(.zero).width * 1.7 : proposal.width ?? 0
            return subviews[0].sizeThatFits(.init(width: width, height: nil))
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .init(width: bounds.width, height: nil))
        }
    }
}

/// Keep MarkdownUI's inline formatting and link actions when a block matches.
/// IDs are owned by each occurrence so identical paragraphs remain independently navigable.
public struct NHMarkdownMatches: PreferenceKey {
    public static let defaultValue = [UUID]()
    public static func reduce(value: inout [UUID], nextValue: () -> [UUID]) { value += nextValue() }
}

private struct MarkdownMatch: ViewModifier {
    let content: MarkdownContent?
    var code: String?
    let highlight: NHHistoryHighlight?
    let selected: UUID?
    @State private var id = UUID()

    private var matches: Bool {
        guard let highlight, !highlight.term.isEmpty else { return false }
        let text = code ?? content?.renderPlainText() ?? ""
        return text.range(of: highlight.term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    func body(content label: Content) -> some View {
        let match = matches
        let current = selected.map { $0 == id } ?? (highlight?.current == true)
        // Change only the background so search never remounts a code block or diagram.
        label.background {
            if match {
                RoundedRectangle(cornerRadius: 3).fill(current ? Color.orange.opacity(0.42) : .yellow.opacity(0.25))
                    #if DEBUG
                        .background(NHActionMarker(identifier: "markdown-match"))
                    #endif
            }
        }
        .id(id).preference(key: NHMarkdownMatches.self, value: match ? [id] : [])
    }
}

public struct NHHistoryHighlight {
    public init(term: String, current: Bool) {
        self.term = term
        self.current = current
    }
    public let term: String
    public let current: Bool

    public func text(_ original: String) -> some View {
        var value = AttributedString(original)
        if !term.isEmpty {
            var start = value.startIndex
            while start < value.endIndex,
                let range = value[start...].range(of: term, options: [.caseInsensitive, .diacriticInsensitive])
            {
                value[range].backgroundColor = current ? Color.orange.opacity(0.65) : Color.yellow.opacity(0.35)
                start = range.upperBound
            }
        }
        return Text(value).textSelection(.enabled)
    }
}
