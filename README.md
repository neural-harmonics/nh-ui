# NeuralHarmonicsUI

SwiftUI and AppKit components for macOS 14 and later. Check out `nh-ui`, `terminal-kit` and `agent-providers` as siblings. With full Xcode selected, run `swift test` in this directory. No host application is needed for these tests.

| Product | Use |
| --- | --- |
| NHUI | Appearance, material surfaces, form rows, shortcut bindings, swatches, editor close decisions and message styling |
| NHWindows | Drag regions, live Standard or Mini sizing, toolbar actions, integrated settings windows, resize handles and display-aware placement |
| NHContentUI | Composer, attachment button, reader, find bar, Markdown, tables, find highlights, code wrapping, syntax highlighting and copy |
| NHDrawer | Typed tabs, membership, navigation, revision checking, search ranking, adaptive card grids, resource columns, row actions, tab strip, name editing, menus, drag scrolling, hover previews and window placement |
| NHTerminalUI | Shared launch location, duplicate dialog, defaults, terminal rows and status, split panes, pane menus, model and effort selection, session fields, appearance overrides, theme browser, picker, repository discovery and refresh, sample terminal, local and SSH folder picker, command blocks and Terminal Agent styling |

Session forms take an `NHSessionHost`. Supply a helper only for hosts that support remote browsing. Caronte accepts a typed remote directory and delegates login to OpenSSH. Virgy provides its worker for remote navigation. The application owns credentials, session identity, authorization and provider execution.

## Terminal session controls

Use `NHSessionDialog.close` for user-initiated window closes. Supply the app’s settings path, a keep action that closes the window and an async stop action that validates the original sessions again before stopping. Internal docking bypasses the dialog. Use `NHSessionSettings` in each app’s Settings and pass `accessory: true` if the app has no Dock icon and always needs its menu bar item.

Render Terminal Kit’s `SessionPane` values with `NHSessionSummary`, `NHSessionPanes`, `NHSessionStatus` and `NHSessionFilter`. Pass the current `expanded` state and an `expand` callback for inline details. Set `inline: true` on `NHSessionPanes` to align the pane details with shelf columns where space permits. Omitting the callback keeps the compact popover. The host restores the selected pane by ID.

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

Use `NHRowOptionsButton` to adjust row height and previews in any drawer. The preference domain belongs to the application. `NHTerminalShelfStatus` renders agent activity, shell state, layout counts and the background start action. The host supplies current status and checks the session before dispatch.

The Markdown block renderer takes a host image provider and code renderer. The terminal default disallows automatic image loading and limits link opening to HTTP and HTTPS. The bundled highlight.js distribution retains its license under Sources/NHContentUI/Resources.


## Window and terminal integration

Use `NHTerminalThemeBrowser` in Settings to manage one Git catalog and `NHTerminalThemePicker` in editors to select a palette. Each app implements `NHThemeStore` with its own observable profile and theme storage. The host applies profile changes and commits each `editThemes` operation atomically. The shared browser tracks installed colors by repository and file path, previews explicit links and refreshes matching palettes.

Use `nhDragBar` for independent window headers. Pass a reset closure for the drawer. The drawer controller stores frames in the host preference domain, relative to the visible area on the selected display. Call `position` after a presentation or display change and `reset` only for an explicit reset.

`NHTerminalLocation` matches a host, folder and executable. Keep the host’s existing configuration intact when the user chooses a match. Resolve the current owner before dispatching `NHTerminalRowActions`. A detached split has one window for all panes. Draggable containers should exclude the complete action strip from their drag surface.

## License

Neural Harmonics UI is licensed under the [Apache License, Version 2.0](LICENSE) (`Apache-2.0`). The bundled highlight.js code retains its [BSD 3-Clause license](Sources/NHContentUI/Resources/highlight.LICENSE).
