import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    let hotkeyManager = HotkeyManager()
    private var preferencesWindow: NSWindow?
    private var browserController: LinkBrowserWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PluginRegistry.shared.bootstrap()
        setupMenuBar()
        registerHotkeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager.stop()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            LinkageURLHandler.handle(url: url)
        }
    }

    private func registerHotkeys() {
        hotkeyManager.register(slot: .action, config: PreferencesStore.shared.actionHotkey) { [weak self] in
            self?.captureAndShowChooser()
        }
        hotkeyManager.register(slot: .history, config: PreferencesStore.shared.historyHotkey) { [weak self] in
            self?.openLinkBrowser()
        }
    }

    // MARK: - Menu bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "link", accessibilityDescription: "Linkage")
        }

        let menu = NSMenu()

        for action in LinkageAction.allCases {
            let item = NSMenuItem(
                title: action.menuTitle,
                action: #selector(statusActionInvoked(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = ActionEnvelope { [weak self] in
                self?.captureAndPerform(action: action)
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let history = NSMenuItem(
            title: "Show History...",
            action: #selector(showLinkBrowserMenuAction),
            keyEquivalent: ""
        )
        history.target = self
        history.keyEquivalent = PreferencesStore.shared.historyHotkey.menuKeyEquivalent
        history.keyEquivalentModifierMask = PreferencesStore.shared.historyHotkey.menuModifierMask
        menu.addItem(history)

        menu.addItem(.separator())

        let actionHotkeyLabel = NSMenuItem(
            title: "Action hotkey: \(PreferencesStore.shared.actionHotkey.displayString)",
            action: nil,
            keyEquivalent: ""
        )
        actionHotkeyLabel.isEnabled = false
        menu.addItem(actionHotkeyLabel)

        let historyHotkeyLabel = NSMenuItem(
            title: "History hotkey: \(PreferencesStore.shared.historyHotkey.displayString)",
            action: nil,
            keyEquivalent: ""
        )
        historyHotkeyLabel.isEnabled = false
        menu.addItem(historyHotkeyLabel)

        menu.addItem(.separator())

        let prefs = NSMenuItem(title: "Preferences...", action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        let about = NSMenuItem(title: "About Linkage", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Linkage", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu

        NotificationCenter.default.addObserver(
            forName: PreferencesStore.hotkeysDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            actionHotkeyLabel.title = "Action hotkey: \(PreferencesStore.shared.actionHotkey.displayString)"
            historyHotkeyLabel.title = "History hotkey: \(PreferencesStore.shared.historyHotkey.displayString)"
            history.keyEquivalent = PreferencesStore.shared.historyHotkey.menuKeyEquivalent
            history.keyEquivalentModifierMask = PreferencesStore.shared.historyHotkey.menuModifierMask
            self.registerHotkeys()
        }
    }

    @objc private func statusActionInvoked(_ sender: NSMenuItem) {
        (sender.representedObject as? ActionEnvelope)?.perform()
    }

    @objc private func showLinkBrowserMenuAction() {
        openLinkBrowser()
    }

    @objc private func openPreferences() {
        if preferencesWindow == nil {
            let rootView = PreferencesView()
                .environmentObject(PreferencesStore.shared)
                .environmentObject(hotkeyManager)
            let hosting = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hosting)
            window.title = "Linkage Preferences"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            preferencesWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: "Lightweight deep links to files, URLs and apps via the linkage:// URL scheme.",
            attributes: [.font: NSFont.systemFont(ofSize: 11)]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            .applicationName: "Linkage",
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Capture & action menu

    func openLinkBrowser() {
        if browserController == nil {
            browserController = LinkBrowserWindowController(
                onAction: { [weak self] action, entry in
                    self?.perform(action, for: entry)
                },
                onChooseActionMenu: { [weak self] entry in
                    self?.showActionMenu(for: entry)
                }
            )
        }
        browserController?.show()
    }

    private func captureAndShowChooser() {
        PluginRegistry.shared.captureFromFrontmostApp { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let reference):
                    self?.showActionMenu(for: reference)
                case .failure(let error):
                    HUDWindow.show(message: error.userMessage)
                }
            }
        }
    }

    private func captureAndPerform(action: LinkageAction) {
        PluginRegistry.shared.captureFromFrontmostApp { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let reference):
                    self?.perform(action, for: reference)
                case .failure(let error):
                    HUDWindow.show(message: error.userMessage)
                }
            }
        }
    }

    func showActionMenu(for reference: TargetReference) {
        let title = PluginRegistry.shared.metadata(for: reference).title
        let supported = PluginRegistry.shared.supportedActions(for: reference)
        let linked: [LinkHistoryEntry]
        if let existing = LinkHistoryStore.shared.findEntry(matching: reference) {
            linked = LinkHistoryStore.shared.linkedEntries(for: existing.id)
        } else {
            linked = []
        }
        showActionMenuPopup(
            title: title,
            supported: supported,
            linkedEntries: linked
        ) { [weak self] action in
            self?.perform(action, for: reference)
        }
    }

    func showActionMenu(for entry: LinkHistoryEntry) {
        let title = PluginRegistry.shared.metadata(for: entry.reference).title
        let supported = PluginRegistry.shared.supportedActions(for: entry.reference)
        let linked = LinkHistoryStore.shared.linkedEntries(for: entry.id)
        showActionMenuPopup(
            title: title,
            supported: supported,
            linkedEntries: linked
        ) { [weak self] action in
            self?.perform(action, for: entry)
        }
    }

    private func showActionMenuPopup(
        title: String,
        supported: Set<LinkageAction>,
        linkedEntries: [LinkHistoryEntry],
        perform: @escaping (LinkageAction) -> Void
    ) {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let actions = LinkageAction.allCases.filter { supported.contains($0) }
        for action in actions {
            let item = NSMenuItem(
                title: "\(action.rawValue). \(action.menuTitle)",
                action: #selector(popupActionInvoked(_:)),
                keyEquivalent: "\(action.rawValue)"
            )
            item.target = self
            item.keyEquivalentModifierMask = []
            item.representedObject = ActionEnvelope { perform(action) }
            menu.addItem(item)
        }

        if !linkedEntries.isEmpty {
            menu.addItem(.separator())
            let linkedHeader = NSMenuItem(title: "Linked (hold ⌘ for actions):", action: nil, keyEquivalent: "")
            linkedHeader.isEnabled = false
            menu.addItem(linkedHeader)
            for linked in linkedEntries {
                addLinkedMenuItem(to: menu, linked: linked)
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func openEntry(_ entry: LinkHistoryEntry) {
        let resolved = LinkHistoryStore.shared.resolveEntry(id: entry.id) ?? entry
        guard let plugin = PluginRegistry.shared.plugin(for: resolved.reference) else {
            HUDWindow.show(message: "No plugin can open this entry")
            return
        }
        plugin.open(resolved.reference) { result in
            DispatchQueue.main.async {
                if case .failure(let error) = result {
                    HUDWindow.show(message: error.userMessage)
                }
            }
        }
    }

    private func addLinkedMenuItem(to menu: NSMenu, linked: LinkHistoryEntry) {
        let metadata = PluginRegistry.shared.metadata(for: linked.reference)

        let main = NSMenuItem(
            title: "→ \(metadata.title)",
            action: #selector(popupActionInvoked(_:)),
            keyEquivalent: ""
        )
        main.target = self
        main.image = metadata.icon
        main.representedObject = ActionEnvelope { [weak self] in
            self?.openEntry(linked)
        }
        menu.addItem(main)

        let supported = PluginRegistry.shared.supportedActions(for: linked.reference)
        for action in LinkageAction.allCases where supported.contains(action) {
            let alt = NSMenuItem(
                title: "    \(action.rawValue). \(action.menuTitle) — \(metadata.title)",
                action: #selector(popupActionInvoked(_:)),
                keyEquivalent: ""
            )
            alt.isAlternate = true
            alt.keyEquivalentModifierMask = .command
            alt.target = self
            alt.image = metadata.icon
            alt.representedObject = ActionEnvelope { [weak self] in
                self?.perform(action, for: linked)
            }
            menu.addItem(alt)
        }
    }

    @objc private func popupActionInvoked(_ sender: NSMenuItem) {
        (sender.representedObject as? ActionEnvelope)?.perform()
    }

    // MARK: - Perform

    func perform(_ action: LinkageAction, for reference: TargetReference) {
        let supported = PluginRegistry.shared.supportedActions(for: reference)
        guard supported.contains(action) else {
            HUDWindow.show(message: "\(action.menuTitle) is not supported for this entry")
            return
        }

        switch action {
        case .copyFile:
            guard let url = PluginRegistry.shared.plugin(for: reference)?.pasteboardURL(for: reference) else {
                HUDWindow.show(message: "Cannot copy file for this entry")
                return
            }
            copyFileToPasteboard(url: url)
        case .copyContainingFolderLink:
            guard let parent = PluginRegistry.shared.plugin(for: reference)?.parentReference(for: reference) else {
                HUDWindow.show(message: "No containing folder available")
                return
            }
            let entry = LinkHistoryStore.shared.record(reference: parent)
            performLinkAction(action, entry: entry)
        case .copyLinkageLink, .copyMarkdownLink:
            let entry = LinkHistoryStore.shared.record(reference: reference)
            performLinkAction(action, entry: entry)
        case .loopToCopiedLink:
            let entry = LinkHistoryStore.shared.record(reference: reference)
            loopEntryToCopiedLink(entry)
        case .sendToInbox:
            let entry = LinkHistoryStore.shared.record(reference: reference)
            sendToCrowInbox(entry)
        }
    }

    func perform(_ action: LinkageAction, for entry: LinkHistoryEntry) {
        let resolved = LinkHistoryStore.shared.resolveEntry(id: entry.id) ?? entry
        switch action {
        case .copyFile:
            guard let url = PluginRegistry.shared.plugin(for: resolved.reference)?.pasteboardURL(for: resolved.reference) else {
                HUDWindow.show(message: "Cannot copy file for this entry")
                return
            }
            copyFileToPasteboard(url: url)
        case .copyContainingFolderLink:
            guard let parent = PluginRegistry.shared.plugin(for: resolved.reference)?.parentReference(for: resolved.reference) else {
                HUDWindow.show(message: "No containing folder available")
                return
            }
            let folderEntry = LinkHistoryStore.shared.record(reference: parent)
            performLinkAction(action, entry: folderEntry)
        case .copyLinkageLink, .copyMarkdownLink:
            let bumped = LinkHistoryStore.shared.bump(id: resolved.id) ?? resolved
            performLinkAction(action, entry: bumped)
        case .loopToCopiedLink:
            loopEntryToCopiedLink(resolved)
        case .sendToInbox:
            let bumped = LinkHistoryStore.shared.bump(id: resolved.id) ?? resolved
            sendToCrowInbox(bumped)
        }
    }

    /// Sends this entry to Crow's `crow://add-card` pipeline. The request id is
    /// stable for the same Linkage UUID and title, so repeating the action does
    /// not create a duplicate Inbox capture.
    private func sendToCrowInbox(_ entry: LinkHistoryEntry) {
        let title = PluginRegistry.shared.metadata(for: entry.reference).title
        let link = LinkageURLHandler.makeLinkageURL(for: entry)
        let requestID = "linkage-\(entry.id.uuidString)-\(Self.stableCaptureHash(title))"
        var components = URLComponents()
        components.scheme = "crow"
        components.host = "add-card"
        components.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "origin", value: "Linkage"),
            URLQueryItem(name: "link", value: link.absoluteString),
            URLQueryItem(name: "requestId", value: requestID)
        ]
        guard let url = components.url else {
            HUDWindow.show(message: "Could not build the Crow capture URL")
            return
        }
        guard NSWorkspace.shared.open(url) else {
            HUDWindow.show(message: "Crow is not installed or cannot accept the capture")
            return
        }
        if PreferencesStore.shared.showNotificationOnCopy {
            HUDWindow.show(message: "Sent \(title) to Crow Inbox")
        }
    }

    private static func stableCaptureHash(_ text: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }

    private func loopEntryToCopiedLink(_ entry: LinkHistoryEntry) {
        guard let otherID = clipboardLinkageID() else {
            HUDWindow.show(message: "Clipboard doesn't contain a linkage link")
            return
        }
        guard otherID != entry.id else {
            HUDWindow.show(message: "Cannot loop an entry to itself")
            return
        }
        guard let other = LinkHistoryStore.shared.resolveEntry(id: otherID) else {
            HUDWindow.show(message: "Linkage link in clipboard isn't in your history")
            return
        }
        LinkHistoryStore.shared.link(entry.id, other.id)

        let aTitle = PluginRegistry.shared.metadata(for: entry.reference).title
        let bTitle = PluginRegistry.shared.metadata(for: other.reference).title
        if PreferencesStore.shared.showNotificationOnCopy {
            HUDWindow.show(message: "Looped \(aTitle) ↔ \(bTitle)")
        }
    }

    private func clipboardLinkageID() -> UUID? {
        let pasteboard = NSPasteboard.general
        guard let raw = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return Self.extractLinkageID(from: raw)
    }

    static func extractLinkageID(from text: String) -> UUID? {
        if let url = URL(string: text),
           url.scheme?.lowercased() == LinkageURLHandler.scheme,
           url.host?.lowercased() == "open",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let idValue = components.queryItems?.first(where: { $0.name == "id" })?.value,
           let uuid = UUID(uuidString: idValue) {
            return uuid
        }
        let pattern = #"linkage://open\?id=([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return UUID(uuidString: String(text[captureRange]))
    }

    private func performLinkAction(_ action: LinkageAction, entry: LinkHistoryEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let url = LinkageURLHandler.makeLinkageURL(for: entry)
        let title = PluginRegistry.shared.metadata(for: entry.reference).title
        let notify = PreferencesStore.shared.showNotificationOnCopy

        if action == .copyMarkdownLink {
            pasteboard.setString("[\(title)](\(url.absoluteString))", forType: .string)
            if notify { HUDWindow.show(message: "Markdown link copied for \(title)") }
        } else {
            pasteboard.setString(url.absoluteString, forType: .string)
            if notify { HUDWindow.show(message: "Linkage copied for \(title)") }
        }
    }

    private func copyFileToPasteboard(url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        if PreferencesStore.shared.showNotificationOnCopy {
            HUDWindow.show(message: "File copied: \(url.lastPathComponent)")
        }
    }
}

@objc final class ActionEnvelope: NSObject {
    let perform: () -> Void
    init(perform: @escaping () -> Void) { self.perform = perform }
}
