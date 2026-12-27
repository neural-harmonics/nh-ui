import NHUI
import SwiftUI

public struct NHDrawerNameField: NSViewRepresentable {
    public init(
        initial: String, label: String = "Workspace name", submit: @escaping (String) -> Bool,
        isCurrent: @escaping () -> Bool = { true }, cancel: @escaping () -> Void
    ) {
        self.initial = initial
        self.label = label
        self.submit = submit
        self.isCurrent = isCurrent
        self.cancel = cancel
    }
    let label: String
    let initial: String
    let submit: (String) -> Bool
    var isCurrent: () -> Bool = { true }
    let cancel: () -> Void

    public func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = label + "…"
        field.stringValue = initial
        field.initial = initial
        field.font = .systemFont(ofSize: 11, weight: .medium)
        field.focusRingType = .none
        field.bezelStyle = .roundedBezel
        field.setAccessibilityLabel(label)
        field.delegate = field
        field.cell?.sendsActionOnEndEditing = false
        return field
    }
    public func updateNSView(_ field: Field, context: Context) {
        field.submit = submit
        field.isCurrent = isCurrent
        field.cancel = cancel
    }
    public final class Field: NSTextField, NSTextFieldDelegate {
        var isCurrent: (() -> Bool)?
        private var finished = false
        private var prompting = false
        var initial = ""
        var submit: ((String) -> Bool)?
        var cancel: (() -> Void)?
        private var monitor: Any?
        public func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.cancelOperation(_:)) {
                guard !finished, isCurrent?() == true else { return true }
                finished = true
                cancel?()
                window?.makeFirstResponder(nil)
                return true
            }
            guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
            guard !finished, isCurrent?() == true else { return true }
            if submit?(textView.string) == true {
                finished = true
                window?.makeFirstResponder(nil)
            } else {
                textView.selectAll(nil)
            }
            return true
        }
        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            guard let window else { return }
            NotificationCenter.default.addObserver(
                self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
                [weak self] event in
                guard let self else { return event }
                if event.window !== self.window || !bounds.contains(convert(event.locationInWindow, from: nil)) {
                    if !requestClose() { return nil }
                }
                return event
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !finished, self.window === window, isCurrent?() == true else { return }
                selectText(nil)
            }
        }
        private func requestClose() -> Bool {
            guard !finished, !prompting, isCurrent?() == true else { return true }
            let value = currentEditor()?.string ?? stringValue
            prompting = true
            defer { prompting = false }
            NHEditorCloseRequest.resolve(
                dirty: value != initial,
                save: {
                    if submit?(value) == true { finished = true }
                },
                discard: {
                    finished = true
                    cancel?()
                })
            if !finished {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isCurrent?() == true else { return }
                    self.window?.makeKeyAndOrderFront(nil)
                    self.selectText(nil)
                }
            }
            return finished
        }

        @objc private func lostFocus() { _ = requestClose() }
    }
}
