import AppKit
import SwiftUI

final class LinkBrowserPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class LinkBrowserWindowController: NSWindowController, NSWindowDelegate {
    let keyState = BrowserKeyState()

    private let onAction: (LinkageAction, LinkHistoryEntry) -> Void
    private let onChooseActionMenu: (LinkHistoryEntry) -> Void

    private var flagsMonitor: Any?

    init(
        onAction: @escaping (LinkageAction, LinkHistoryEntry) -> Void,
        onChooseActionMenu: @escaping (LinkHistoryEntry) -> Void
    ) {
        self.onAction = onAction
        self.onChooseActionMenu = onChooseActionMenu

        let panel = LinkBrowserPanel(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: panel)
        panel.delegate = self
        rebuildContent()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        if let window, !window.isVisible {
            window.center()
        }
        rebuildContent()
        installFlagsMonitor()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        removeFlagsMonitor()
        keyState.commandHeld = false
    }

    func windowDidResignKey(_ notification: Notification) {
        keyState.commandHeld = false
    }

    private func installFlagsMonitor() {
        guard flagsMonitor == nil else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.keyState.commandHeld = event.modifierFlags.contains(.command)
            return event
        }
    }

    private func removeFlagsMonitor() {
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
            flagsMonitor = nil
        }
    }

    private func rebuildContent() {
        guard let window else { return }
        let view = LinkBrowserView(
            keyState: keyState,
            onAction: { [weak self] action, entry in
                self?.close()
                DispatchQueue.main.async { [weak self] in
                    self?.onAction(action, entry)
                }
            },
            onChooseActionMenu: { [weak self] entry in
                self?.close()
                DispatchQueue.main.async { [weak self] in
                    self?.onChooseActionMenu(entry)
                }
            },
            onClose: { [weak self] in
                self?.close()
            }
        )
        window.contentViewController = NSHostingController(rootView: view)
    }
}
