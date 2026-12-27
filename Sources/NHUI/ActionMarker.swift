import SwiftUI

#if DEBUG
    public struct NHActionMarker: NSViewRepresentable {
        public init(identifier: String) { self.identifier = identifier }
        let identifier: String
        public final class Marker: NSView {
            public override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }
        public func makeNSView(context: Context) -> Marker { Marker() }
        public func updateNSView(_ view: Marker, context: Context) { view.identifier = .init(identifier) }
    }
#endif
