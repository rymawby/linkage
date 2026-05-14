import AppKit
import Combine
import ServiceManagement

struct HotkeyConfig: Codable, Equatable {
    var keyCode: UInt16
    var modifierFlagsRaw: UInt

    var modifierFlags: NSEvent.ModifierFlags {
        get { NSEvent.ModifierFlags(rawValue: modifierFlagsRaw) }
        set { modifierFlagsRaw = newValue.rawValue }
    }

    static let actionDefault = HotkeyConfig(
        keyCode: 0x08,
        modifierFlagsRaw: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    static let historyDefault = HotkeyConfig(
        keyCode: 0x25,
        modifierFlagsRaw: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    var displayString: String {
        var parts: [String] = []
        let flags = modifierFlags
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(KeyCodeMap.string(for: keyCode))
        return parts.joined()
    }

    var menuKeyEquivalent: String {
        KeyCodeMap.menuEquivalent(for: keyCode).lowercased()
    }

    var menuModifierMask: NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        let flags = modifierFlags
        if flags.contains(.command) { mask.insert(.command) }
        if flags.contains(.shift) { mask.insert(.shift) }
        if flags.contains(.option) { mask.insert(.option) }
        if flags.contains(.control) { mask.insert(.control) }
        return mask
    }
}

final class PreferencesStore: ObservableObject {
    static let shared = PreferencesStore()
    static let hotkeysDidChange = Notification.Name("LinkagePreferencesStore.hotkeysDidChange")

    private let defaults = UserDefaults.standard
    private enum Key {
        static let actionHotkey = "hotkey"
        static let historyHotkey = "historyHotkey"
        static let showNotification = "showNotificationOnCopy"
        static let launchAtLogin = "launchAtLogin"
    }

    @Published var actionHotkey: HotkeyConfig {
        didSet {
            persist(actionHotkey, forKey: Key.actionHotkey)
            NotificationCenter.default.post(name: Self.hotkeysDidChange, object: nil)
        }
    }

    @Published var historyHotkey: HotkeyConfig {
        didSet {
            persist(historyHotkey, forKey: Key.historyHotkey)
            NotificationCenter.default.post(name: Self.hotkeysDidChange, object: nil)
        }
    }

    @Published var showNotificationOnCopy: Bool {
        didSet { defaults.set(showNotificationOnCopy, forKey: Key.showNotification) }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Key.launchAtLogin)
            applyLaunchAtLogin(launchAtLogin)
        }
    }

    private init() {
        self.actionHotkey = Self.loadHotkey(defaults: defaults, key: Key.actionHotkey) ?? .actionDefault
        self.historyHotkey = Self.loadHotkey(defaults: defaults, key: Key.historyHotkey) ?? .historyDefault

        if defaults.object(forKey: Key.showNotification) == nil {
            self.showNotificationOnCopy = true
        } else {
            self.showNotificationOnCopy = defaults.bool(forKey: Key.showNotification)
        }

        self.launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
    }

    private static func loadHotkey(defaults: UserDefaults, key: String) -> HotkeyConfig? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotkeyConfig.self, from: data)
    }

    private func persist(_ hotkey: HotkeyConfig, forKey key: String) {
        if let data = try? JSONEncoder().encode(hotkey) {
            defaults.set(data, forKey: key)
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                }
            }
        } catch {
            NSLog("Linkage: failed to toggle launch at login: \(error)")
        }
    }
}
