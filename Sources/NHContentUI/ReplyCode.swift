import JavaScriptCore
import NHUI
import SwiftUI

/// Run the bundled highlighter once per uncached block, off the main actor.
/// Only text and token names cross back to Swift. No HTML or user script runs.
public actor NHReplySyntax {
    public static let shared = NHReplySyntax()
    private final class Tokens {
        let runs: [[String]]
        init(_ runs: [[String]]) { self.runs = runs }
    }
    private let cache = NSCache<NSString, Tokens>()
    private lazy var tokenize: JSValue? = {
        let url = Bundle.module.url(forResource: "highlight.min", withExtension: "js")
        guard let url, let script = try? String(contentsOf: url, encoding: .utf8), let js = JSContext() else {
            return nil
        }
        js.evaluateScript(script)
        return js.evaluateScript(
            """
            (function(code, language) {
                if (!hljs.getLanguage(language)) return []
                const runs = []
                function visit(node, scope) {
                    if (typeof node === 'string') runs.push([node, scope])
                    else for (const child of node.children) visit(child, node.scope || scope)
                }
                visit(hljs.highlight(code, {language, ignoreIllegals:true})._emitter.rootNode, '')
                return runs
            })
            """)
    }()

    init() {
        cache.totalCostLimit = 8 << 20
        cache.countLimit = 128
    }

    public func tokens(_ code: String, language: String) -> [[String]] {
        guard !language.isEmpty, language.utf8.count < 64, code.utf8.count < 250_000, !Task.isCancelled else {
            return []
        }
        let key = (language + "\n" + code) as NSString
        if let value = cache.object(forKey: key) { return value.runs }
        let runs = tokenize?.call(withArguments: [code, language])?.toArray() as? [[String]] ?? []
        guard runs.allSatisfy({ $0.count == 2 }), runs.map({ $0[0] }).joined() == code else { return [] }
        cache.setObject(Tokens(runs), forKey: key, cost: code.utf8.count + runs.count * 64)
        return runs
    }

    public func highlight(_ code: String, language: String, dark: Bool, contrast: Bool) -> AttributedString {
        var result = AttributedString()
        for run in tokens(code, language: language) {
            var part = AttributedString(run[0])
            switch run[1].split(separator: ".").first {
            case "keyword", "selector-tag", "tag", "meta":
                part.foregroundColor =
                    dark ? Color(red: 0.93, green: 0.68, blue: 1) : Color(red: 0.48, green: 0.11, blue: 0.51)
            case "string", "regexp", "attr", "attribute":
                part.foregroundColor =
                    dark ? Color(red: 0.57, green: 0.89, blue: 0.70) : Color(red: 0.03, green: 0.36, blue: 0.22)
            case "number", "literal", "variable", "symbol":
                part.foregroundColor =
                    dark ? Color(red: 0.60, green: 0.79, blue: 1) : Color(red: 0.04, green: 0.28, blue: 0.66)
            case "title", "type", "built_in", "function":
                part.foregroundColor =
                    dark ? Color(red: 1, green: 0.8, blue: 0.55) : Color(red: 0.52, green: 0.25, blue: 0.03)
            case "comment": part.foregroundColor = contrast ? .primary : .secondary
            default: break
            }
            result += part
        }
        return result.characters.isEmpty ? AttributedString(code) : result
    }
}

public struct NHReplyCode: View {
    public init(code: String, language: String?, points: CGFloat) {
        self.code = code
        self.language = language
        self.points = points
    }
    let code: String
    let language: String?
    let points: CGFloat
    @State private var wrap = true
    @State private var styled: AttributedString?
    @State private var copied = false
    private var appearance = NHAppearanceSettings()

    private var label: String { language?.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" }
    private var syntax: String {
        let name = label.lowercased()
        return [
            "sh": "bash", "zsh": "bash", "py": "python", "ts": "typescript", "js": "javascript", "rs": "rust",
            "html": "xml",
        ][name] ?? name
    }

    public var body: some View {
        let palette = appearance.palette
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(verbatim: label.isEmpty ? "Code" : label).font(.caption.bold()).lineLimit(1)
                Spacer(minLength: 4)
                Toggle(isOn: $wrap) { Label("Wrap lines", systemImage: "text.alignleft") }
                    .toggleStyle(.button).labelStyle(.iconOnly).help("Wrap lines")
                    #if DEBUG
                        .background(NHActionMarker(identifier: "reply-code-wrap"))
                    #endif
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.borderless).accessibilityLabel("Copy code")
            }.controlSize(.small).padding(.horizontal, 10).padding(.vertical, 6)
            Divider()
            if wrap { source } else { ScrollView(.horizontal) { source.fixedSize(horizontal: true, vertical: true) } }
        }
        .background(palette.field, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(palette.rim).allowsHitTesting(false) }
        .task(id: [code, syntax, String(palette.dark), String(palette.increasedContrast)]) {
            let value = await NHReplySyntax.shared.highlight(
                code, language: syntax, dark: palette.dark, contrast: palette.increasedContrast)
            if !Task.isCancelled { styled = value }
        }
        .task(id: copied) {
            if copied {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { copied = false }
            }
        }
    }
    private var source: some View {
        Text(styled ?? AttributedString(code)).font(.system(size: points, design: .monospaced))
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
    }
}
