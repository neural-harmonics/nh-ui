import AppKit
import Carbon

public struct NHShortcutBinding: Codable, Equatable {
    public let keyCode: UInt16
    public let modifiers: UInt32
    public let keyName: String

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
        kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
    ].map(UInt16.init)
    private static let modifierNames: [(NSEvent.ModifierFlags, UInt32, String, String)] = [
        (.control, UInt32(controlKey), "⌃", "Control"),
        (.option, UInt32(optionKey), "⌥", "Option"),
        (.shift, UInt32(shiftKey), "⇧", "Shift"),
        (.command, UInt32(cmdKey), "⌘", "Command"),
    ]

    public init?(keyCode: UInt16, modifiers: UInt32, letter: String? = nil) {
        let allowedModifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        guard modifiers & ~allowedModifiers == 0 else { return nil }
        if let index = Self.functionKeys.firstIndex(of: keyCode) {
            keyName = "F\(index + 1)"
        } else if keyCode == UInt16(kVK_Tab), modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 {
            keyName = "Tab"
        } else {
            guard modifiers & UInt32(controlKey | optionKey | cmdKey) != 0,
                let letter = letter?.uppercased(), let ascii = letter.first?.asciiValue,
                letter.count == 1, (65...90).contains(ascii)
            else { return nil }
            keyName = letter
        }
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    private init(keyCode: UInt16, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    private static let terminalKeys: [UInt16: String] = [
        UInt16(kVK_ANSI_Equal): "=", UInt16(kVK_ANSI_Minus): "-", UInt16(kVK_ANSI_0): "0",
        UInt16(kVK_ANSI_Comma): ",", UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓", UInt16(kVK_Home): "Home", UInt16(kVK_End): "End",
    ]

    public static func terminalBinding(keyCode: UInt16, modifiers: UInt32, letter: String?) -> Self? {
        if let standard = Self(keyCode: keyCode, modifiers: modifiers, letter: letter) { return standard }
        guard modifiers & UInt32(controlKey | optionKey | cmdKey) != 0,
            modifiers & ~UInt32(controlKey | optionKey | shiftKey | cmdKey) == 0,
            let name = terminalKeys[keyCode]
        else { return nil }
        return Self(keyCode: keyCode, modifiers: modifiers, keyName: name)
    }

    public init?(event: NSEvent, terminal: Bool = false) {
        let modifiers = Self.modifierNames.reduce(UInt32(0)) { result, modifier in
            event.modifierFlags.contains(modifier.0) ? result | modifier.1 : result
        }
        let letter = Self.functionKeys.contains(event.keyCode) ? nil : Self.unmodifiedLetter(for: event.keyCode)
        guard
            let value = terminal
                ? Self.terminalBinding(keyCode: event.keyCode, modifiers: modifiers, letter: letter)
                : Self(keyCode: event.keyCode, modifiers: modifiers, letter: letter)
        else { return nil }
        self = value
    }

    private static func unmodifiedLetter(for keyCode: UInt16) -> String? {
        guard let input = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData),
            let bytes = CFDataGetBytePtr(Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue())
        else { return nil }
        var state: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, characters.count, &length, &characters)
        return status == noErr ? String(decoding: characters.prefix(length), as: UTF16.self) : nil
    }

    public var display: String {
        Self.modifierNames.filter { modifiers & $0.1 != 0 }.map { $0.2 }.joined() + keyName
    }

    public var menuModifiers: NSEvent.ModifierFlags {
        Self.modifierNames.reduce(into: NSEvent.ModifierFlags()) { flags, entry in
            if modifiers & entry.1 != 0 { flags.insert(entry.0) }
        }
    }

    public var menuKey: String {
        if let index = Self.functionKeys.firstIndex(of: keyCode) {
            return String(UnicodeScalar(NSF1FunctionKey + index)!)
        }
        let keys = [
            "←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey, "↑": NSUpArrowFunctionKey,
            "↓": NSDownArrowFunctionKey, "Home": NSHomeFunctionKey, "End": NSEndFunctionKey,
        ]
        if let key = keys[keyName] { return String(UnicodeScalar(key)!) }
        return keyName == "Tab" ? "\t" : keyName.lowercased()
    }

    public var spoken: String {
        (Self.modifierNames.filter { modifiers & $0.1 != 0 }.map { $0.3 } + [keyName]).joined(separator: " ")
    }

    public func matches(_ other: Self) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }
}
