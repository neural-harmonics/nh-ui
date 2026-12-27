import AppKit

public final class NHEditorCloseRequest {
    public init() {}
    public var handler: (() -> Void)?
    public var request: ((@escaping () -> Void) -> Void)?

    public static func resolve(dirty: Bool, save: () -> Void, discard: () -> Void) {
        guard dirty else {
            discard()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Save configuration changes?"
        alert.informativeText = "Your draft will remain open if saving fails."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Continue editing").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: save()
        case .alertSecondButtonReturn: discard()
        default: break
        }
    }
}
