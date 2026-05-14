import SwiftUI
import AppKit

struct PreferencesView: View {
    @EnvironmentObject private var prefs: PreferencesStore

    var body: some View {
        Form {
            Section("Hotkeys") {
                HStack {
                    Text("Open chooser for Finder selection:")
                    Spacer()
                    HotkeyRecorderField(hotkey: $prefs.actionHotkey)
                        .frame(width: 160)
                }
                HStack {
                    Text("Open linkage history:")
                    Spacer()
                    HotkeyRecorderField(hotkey: $prefs.historyHotkey)
                        .frame(width: 160)
                }
                Text("Click a field, then press a new combination. Press Esc to cancel. At least one modifier (⌘/⇧/⌥/⌃) is required.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Toggle("Show notification on copy", isOn: $prefs.showNotificationOnCopy)
                Toggle("Launch at login", isOn: $prefs.launchAtLogin)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 360)
        .navigationTitle("Linkage Preferences")
    }
}

struct HotkeyRecorderField: NSViewRepresentable {
    @Binding var hotkey: HotkeyConfig

    func makeNSView(context: Context) -> HotkeyRecorderView {
        let view = HotkeyRecorderView()
        view.hotkey = hotkey
        view.onChange = { newValue in
            hotkey = newValue
        }
        return view
    }

    func updateNSView(_ nsView: HotkeyRecorderView, context: Context) {
        nsView.hotkey = hotkey
        nsView.refresh()
    }
}

final class HotkeyRecorderView: NSView {
    var hotkey: HotkeyConfig = .actionDefault
    var onChange: ((HotkeyConfig) -> Void)?

    private let label = NSTextField(labelWithString: "")
    private var isRecording = false {
        didSet { refresh() }
    }
    private var localMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 26),
        ])

        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
        installLocalMonitor()
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        removeLocalMonitor()
        return super.resignFirstResponder()
    }

    func refresh() {
        if isRecording {
            label.stringValue = "Press shortcut..."
            label.textColor = .secondaryLabelColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        } else {
            label.stringValue = hotkey.displayString
            label.textColor = .labelColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    private func installLocalMonitor() {
        removeLocalMonitor()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == 0x35 {
                self.isRecording = false
                self.removeLocalMonitor()
                self.window?.makeFirstResponder(nil)
                return nil
            }
            guard !modifiers.isEmpty else { return event }
            let newHotkey = HotkeyConfig(keyCode: event.keyCode, modifierFlagsRaw: modifiers.rawValue)
            self.hotkey = newHotkey
            self.onChange?(newHotkey)
            self.isRecording = false
            self.removeLocalMonitor()
            self.window?.makeFirstResponder(nil)
            return nil
        }
    }

    private func removeLocalMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }
}
