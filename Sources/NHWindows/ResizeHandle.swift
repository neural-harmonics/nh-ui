import SwiftUI

public struct NHResizeHandle: NSViewRepresentable {
    public init() {}
    public func makeNSView(context: Context) -> Grip { Grip() }
    public func updateNSView(_ view: Grip, context: Context) {}

    public final class Grip: NSView {
        private var drag: (pointer: NSPoint, frame: NSRect, area: NSRect)?

        public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        public override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        public override func draw(_ dirtyRect: NSRect) {
            NSColor.secondaryLabelColor.setStroke()
            let marks = NSBezierPath()
            marks.lineWidth = 1
            for inset in [CGFloat(8), 12, 16] {
                marks.move(to: NSPoint(x: bounds.maxX - inset, y: 4))
                marks.line(to: NSPoint(x: bounds.maxX - 4, y: inset))
            }
            marks.stroke()
        }
        public override func mouseDown(with event: NSEvent) {
            guard let window, let area = window.screen?.visibleFrame else { return }
            drag = (window.convertPoint(toScreen: event.locationInWindow), window.frame, area)
        }
        public override func mouseDragged(with event: NSEvent) {
            guard let drag, let window else { return }
            let pointer = window.convertPoint(toScreen: event.locationInWindow)
            let width = min(
                drag.area.maxX - drag.frame.minX,
                max(window.minSize.width, drag.frame.width + pointer.x - drag.pointer.x))
            let height = min(
                drag.frame.maxY - drag.area.minY,
                max(window.minSize.height, drag.frame.height + drag.pointer.y - pointer.y))
            window.setFrame(
                NSRect(x: drag.frame.minX, y: drag.frame.maxY - height, width: width, height: height), display: true)
        }
        public override func mouseUp(with event: NSEvent) {
            if let drag, let window, window.frame.size != drag.frame.size {
                NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
            }
            drag = nil
        }
    }
}
