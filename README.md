# NeuralHarmonicsUI

SwiftUI and AppKit components for macOS 14 and later. Check out `nh-ui`, `terminal-kit` and `agent-providers` as siblings. With full Xcode selected, run `swift test` in this directory. No host application is needed for these tests.

| Product | Use |
| --- | --- |
| NHUI | Appearance, material surfaces, form rows, shortcut bindings, swatches and message styling |
| NHWindows | Drag regions, live Standard or Mini sizing, toolbar actions and display-aware placement |
| NHContentUI | Markdown, tables, find highlights, code wrapping, syntax highlighting and copy |
| NHDrawer | Typed tabs, membership, navigation, revision checking, rows, tab strip and window presentation |
| NHTerminalUI | Session fields, appearance overrides, theme repository discovery and parsing, sample terminal, local and SSH folder picker, command blocks and Terminal Agent styling |

## Drawer ownership

Create one service per library on the main actor. Pass it to the view and to menu handlers. Save movable tabs only. The host supplies its permanent leading tabs. Use a URL in the host's application support directory and present load failures before mounting any session.

```swift
import NHDrawer
import Foundation

@MainActor func openLibrary(at url: URL) throws -> NHDrawerService {
    try NHDrawerService(
        fixed: [.init(.fixed("terminals"), title: "Terminals", placement: .fixed)],
        store: NHDrawerFileStore(url: url))
}
```

Call `reconcile` with the complete catalog after a successful resource change. A filtered search result is never a catalog. Resource kinds are part of identity. The same terminal can appear in multiple groups. Hosts resolve a resource to its existing runtime before opening it.

`createTab` inserts among all movable tabs. `moveTab` indexes only visible movable tabs and leaves hidden slots intact. Durable commands throw before publishing on failure. Preserve the editor draft, reload after a revision conflict and compare the user's original values before retrying. Undo restores the last durable edit and filters deleted resources against the latest catalog. Navigation and search remain in memory. A false return from `back()` allows the host to hide the drawer.

The Markdown block renderer takes a host image provider and code renderer. The terminal default disallows automatic image loading and limits link opening to HTTP and HTTPS. The bundled highlight.js distribution retains its license under Sources/NHContentUI/Resources.
