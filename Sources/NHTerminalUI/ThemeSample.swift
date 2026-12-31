import SwiftTerm
import SwiftUI
import TerminalKit

/// A fixed transcript, never input to a real shell. Each width uses complete
/// lines so escape sequences and wide glyphs are never sliced while resizing.
public enum NHThemeTranscript {
    public static func drawing(columns: Int, rows: Int, directory: String?, project: String = "Virgy") -> String {
        let esc = "\u{1b}["
        func paint(_ code: String, _ text: String) -> String { esc + code + "m" + text + esc + "0m" }
        let arrow = paint("1;32", "❯") + " "
        let wide = columns >= 48
        let clean = directory?.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let location =
            clean.map { String(String.UnicodeScalarView($0)) }
            ?? (columns >= 30 ? "~/Projects/" + project : "~/" + project)
        let path = location.count > columns - 12 ? "…" + String(location.suffix(max(1, columns - 13))) : location
        let header = paint("1;36", path) + " " + paint("35", "git:(") + paint("1;31", "main") + paint("35", ")")
        let files = [
            arrow + "ls -la",
            (wide ? "drwxr-xr-x  8  dev  staff   256 B  " : "drwxr-xr-x  ") + paint("1;34", "App/"),
            (wide ? "-rw-r--r--  1  dev  staff   2.1 K  " : "-rw-r--r--  ") + paint("4", "README.md"),
            (wide ? "lrwxr-xr-x  1  dev  staff   9 B    " : "lrwxr-xr-x  ") + paint("36", "bin")
                + paint("90", " → .build"),
        ]
        let git = [
            arrow + "git status --short",
            paint("32", "A ") + " Tests/Theme.swift",
            paint("31", " M") + " App/Terminal.swift",
            paint("91", "??") + " notes.md",
        ]
        let build = [
            arrow + "swift build",
            paint("90", "[3/3] ") + paint("36", "Linking ") + project,
            paint("1;33", "warning: ") + paint("3", "unused value"),
            paint("1;32", "✓ ") + "Build complete" + paint("90", "  (12.04s)"),
        ]
        let tests = [arrow + "swift test", paint("1;32", "✓ ") + "12 tests passed"]
        let lines: [String]
        if columns < 14 || rows < 4 {
            lines = columns >= 6 ? [arrow + "ls", paint("1;34", "App/")] : []
        } else if rows < 8 || columns < 26 {
            lines =
                [arrow + "git status", paint("32", "A ") + " README.md", paint("31", " M") + " App.swift"]
                + (rows >= 6 ? [arrow + "swift build", paint("32", "✓ Done")] : [])
        } else {
            let compile = rows >= 10 ? build : [build[0], build[3]]
            var groups = rows >= 14 ? [[header], files, git, compile] : [[header], git, compile]
            if rows >= 16 || (12...13).contains(rows) { groups.append(tests) }
            lines = groups.enumerated().flatMap { index, group in
                index > 0 && rows >= 20 ? [""] + group : group
            }
        }
        return esc + "0m" + esc + "2J" + esc + "H"
            + (Array(lines.prefix(max(0, rows - 1))) + [arrow]).joined(separator: "\r\n")
    }
}

public struct NHTerminalThemeSample: View {
    public init(style: PaneStyle, tracking: Bool = true, directory: String? = nil, project: String = "Virgy") {
        self.style = style
        self.tracking = tracking
        self.project = project
        self.directory = directory
    }
    let project: String
    let style: PaneStyle
    var tracking = true
    var directory: String?
    @AppStorage("terminalBlocks") private var blocks = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public var body: some View {
        let inline = tracking && (style.profile.blocks ?? blocks)
        VStack(spacing: 0) {
            if inline {
                InlineCommandPreview(style: style)
            }
            grid(promptOnly: inline)
        }
        .background(Color(nsColor: ShellPalette.color(style.palette.background)))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.secondary.opacity(0.24)))
    }

    private func grid(promptOnly: Bool) -> some View {
        var sample = style
        if reduceMotion { sample.profile.blink = false }
        let line = ceil(NSLayoutManager().defaultLineHeight(for: sample.profile.font))
        return ThemeGrid(project: project, style: sample, directory: directory, promptOnly: promptOnly)
            .frame(height: promptOnly ? line + 8 : nil)
            .padding(.horizontal, promptOnly ? 4 : 12)
            .padding(.vertical, promptOnly ? 0 : 12)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Terminal preview, \(style.palette.id), \(style.profile.font.displayName ?? style.profile.family), \(style.profile.points) points"
            )
    }
}

private struct ThemeGrid: NSViewRepresentable {
    let project: String
    let style: PaneStyle
    let directory: String?
    let promptOnly: Bool
    func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateNSView(_ view: Surface, context: Context) {
        view.configure(style, directory: directory, project: project, promptOnly: promptOnly)
    }

    final class Surface: NSView {
        private final class SampleTerminal: TerminalView {
            override var canBecomeKeyView: Bool { false }
        }
        private let grid = SampleTerminal(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
        private var applied: PaneStyle?
        private var directory: String?
        private var project = ""
        private var promptOnly = false
        private var lastSize: (columns: Int, rows: Int)?
        override init(frame: NSRect) {
            super.init(frame: frame)
            grid.subviews.compactMap { $0 as? NSScroller }.forEach { $0.isHidden = true }
            grid.caretViewTracksFocus = false
            addSubview(grid)
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func configure(_ style: PaneStyle, directory: String?, project: String, promptOnly: Bool) {
            guard style != applied || self.directory != directory || self.project != project || self.promptOnly != promptOnly else { return }
            self.promptOnly = promptOnly
            self.project = project
            self.directory = directory
            style.apply(to: grid, previous: applied)
            applied = style
            lastSize = nil
            needsLayout = true
        }
        override func layout() {
            super.layout()
            guard applied != nil, bounds.width > 0, bounds.height > 0 else { return }
            if grid.frame != bounds { grid.frame = bounds }
            let terminal = grid.getTerminal()
            let size = (terminal.cols, terminal.rows)
            guard lastSize?.columns != size.0 || lastSize?.rows != size.1 else { return }
            grid.feed(
                text: promptOnly ? "\u{1b}[0m\u{1b}[2J\u{1b}[H\u{1b}[1;32m❯\u{1b}[0m " : NHThemeTranscript.drawing(
                    columns: size.0, rows: size.1, directory: directory, project: project))
            lastSize = size
        }
    }
}
