import AppKit
import Carbon.HIToolbox

enum KeyCodeMap {
    static func string(for keyCode: UInt16) -> String {
        if let special = specialNames[keyCode] {
            return special
        }
        return charactersForKeyCode(keyCode)?.uppercased() ?? "Key \(keyCode)"
    }

    static func menuEquivalent(for keyCode: UInt16) -> String {
        if let menu = menuSpecial[keyCode] {
            return menu
        }
        return charactersForKeyCode(keyCode) ?? ""
    }

    private static let specialNames: [UInt16: String] = [
        0x24: "↩",
        0x4C: "⌅",
        0x30: "⇥",
        0x31: "Space",
        0x33: "⌫",
        0x35: "⎋",
        0x73: "↖",
        0x77: "↘",
        0x74: "⇞",
        0x79: "⇟",
        0x7B: "←",
        0x7C: "→",
        0x7D: "↓",
        0x7E: "↑",
        0x7A: "F1",
        0x78: "F2",
        0x63: "F3",
        0x76: "F4",
        0x60: "F5",
        0x61: "F6",
        0x62: "F7",
        0x64: "F8",
        0x65: "F9",
        0x6D: "F10",
        0x67: "F11",
        0x6F: "F12",
    ]

    private static let menuSpecial: [UInt16: String] = [
        0x24: "\r",
        0x30: "\t",
        0x31: " ",
        0x35: "\u{1B}",
        0x7B: String(unicodeScalar: NSLeftArrowFunctionKey),
        0x7C: String(unicodeScalar: NSRightArrowFunctionKey),
        0x7D: String(unicodeScalar: NSDownArrowFunctionKey),
        0x7E: String(unicodeScalar: NSUpArrowFunctionKey),
    ]

    private static func charactersForKeyCode(_ keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else {
            return nil
        }
        guard let layoutDataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(layoutDataPtr).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        let maxLength = 4
        var length = 0
        var chars = [UniChar](repeating: 0, count: maxLength)

        let status = layoutData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            let layout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                maxLength,
                &length,
                &chars
            )
        }

        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}

private extension String {
    init(unicodeScalar value: Int) {
        if let scalar = Unicode.Scalar(value) {
            self = String(scalar)
        } else {
            self = ""
        }
    }
}
