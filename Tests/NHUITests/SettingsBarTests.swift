import NHUI
import NHWindows
import SwiftUI
import XCTest

final class SettingsBarTests: XCTestCase {
    @MainActor func testSettingsBarFitsBothSizesAndKeepsItsDragTarget() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func dragRegion(_ view: NSView) -> NHWindowDragRegion.DragView? {
            if let drag = view as? NHWindowDragRegion.DragView { return drag }
            return view.subviews.lazy.compactMap(dragRegion).first
        }
        for style in NHDragBarStyle.allCases {
            defaults.set(style.rawValue, forKey: "dragBarStyle")
            let bar = NSHostingView(rootView: NHSettingsBar("Application Settings") {}
                .frame(width: 520).defaultAppStorage(defaults))
            bar.frame.size = bar.fittingSize
            bar.layoutSubtreeIfNeeded()
            XCTAssertEqual(bar.bounds.height, style.height)
            XCTAssertEqual(try XCTUnwrap(dragRegion(bar)).bounds.size, bar.bounds.size)
        }
    }
}
