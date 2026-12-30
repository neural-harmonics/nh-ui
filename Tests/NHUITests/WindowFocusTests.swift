import AppKit
@testable import NHWindows
import XCTest

final class WindowFocusTests: XCTestCase {
    @MainActor func testTabMouseAndWindowLifetime() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        let other = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        let focus = NHWindowFocusController.forWindow(window)
        let second = NHWindowFocusController.forWindow(other)
        func tab(_ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\t",
                charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
        }
        XCTAssertFalse(focus.navigating)
        focus.observe(tab(.control))
        XCTAssertFalse(focus.navigating)
        for modifiers: NSEvent.ModifierFlags in [[], .shift] {
            focus.observe(tab(modifiers))
            second.observe(tab(modifiers))
            XCTAssertTrue(focus.navigating)
            XCTAssertFalse(second.navigating)
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
            XCTAssertTrue(focus.navigating)
            focus.observe(try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)))
            XCTAssertFalse(focus.navigating)
        }
        for event in [NSWindow.willMiniaturizeNotification, NSWindow.willCloseNotification] {
            focus.observe(tab([]))
            NotificationCenter.default.post(name: event, object: window)
            XCTAssertFalse(focus.navigating)
        }
    }
}
