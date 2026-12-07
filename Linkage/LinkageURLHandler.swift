import AppKit

enum LinkageAction: Int, CaseIterable {
    case copyLinkageLink = 1
    case copyMarkdownLink = 2
    case copyContainingFolderLink = 3
    case copyFile = 4
    case loopToCopiedLink = 5
    case sendToInbox = 6

    var menuTitle: String {
        switch self {
        case .copyLinkageLink: return "Copy linkage link"
        case .copyMarkdownLink: return "Copy markdown link"
        case .copyContainingFolderLink: return "Copy containing folder linkage link"
        case .copyFile: return "Copy file"
        case .loopToCopiedLink: return "Loop to copied link"
        case .sendToInbox: return "Send to Crow Inbox"
        }
    }

    var shortLabel: String {
        switch self {
        case .copyLinkageLink: return "Linkage"
        case .copyMarkdownLink: return "Markdown"
        case .copyContainingFolderLink: return "Folder"
        case .copyFile: return "File"
        case .loopToCopiedLink: return "Loop"
        case .sendToInbox: return "Inbox"
        }
    }

    static func parse(_ raw: String?) -> LinkageAction? {
        guard let raw = raw?.lowercased() else { return nil }
        switch raw {
        case "copylinkage", "linkage", "copy", "link", "1": return .copyLinkageLink
        case "copymarkdown", "markdown", "md", "2": return .copyMarkdownLink
        case "copyfolder", "folder", "containingfolder", "3": return .copyContainingFolderLink
        case "copyfile", "file", "4": return .copyFile
        case "loop", "looptocopied", "looptocopiedlink", "5": return .loopToCopiedLink
        case "sendtoinbox", "sendtocrow", "crow", "inbox", "6": return .sendToInbox
        default: return nil
        }
    }
}

enum LinkageURLHandler {
    static let scheme = "linkage"

    static func makeLinkageURL(for entry: LinkHistoryEntry) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "id", value: entry.id.uuidString)]
        return components.url ?? URL(string: "\(scheme)://open?id=\(entry.id.uuidString)")!
    }

    static func handle(url: URL) {
        guard url.scheme?.lowercased() == scheme else { return }
        let host = url.host?.lowercased() ?? ""
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        switch host {
        case "open":
            handleOpen(components: components)
        case "capture":
            handleCapture(components: components)
        case "store":
            handleStore(components: components)
        case "history":
            handleHistory()
        default:
            presentError("Unsupported Linkage URL: \(url.absoluteString)")
        }
    }

    private static func handleOpen(components: URLComponents?) {
        let items = components?.queryItems ?? []

        if let idValue = items.first(where: { $0.name == "id" })?.value,
           let uuid = UUID(uuidString: idValue) {
            guard let entry = LinkHistoryStore.shared.resolveEntry(id: uuid) else {
                presentError("This linkage entry is not in your local history.")
                return
            }
            guard let plugin = PluginRegistry.shared.plugin(for: entry.reference) else {
                presentError("No plugin can open this entry.")
                return
            }
            plugin.open(entry.reference) { result in
                if case .failure(let error) = result {
                    DispatchQueue.main.async { presentError(error.userMessage) }
                }
            }
            return
        }

        if let pathValue = items.first(where: { $0.name == "path" })?.value,
           !pathValue.isEmpty {
            let expanded = (pathValue as NSString).expandingTildeInPath
            let ref = PluginRegistry.shared.makeReference(forPath: expanded)
            PluginRegistry.shared.plugin(for: ref)?.open(ref) { result in
                if case .failure(let error) = result {
                    DispatchQueue.main.async { presentError(error.userMessage) }
                }
            }
            return
        }

        if let urlValue = items.first(where: { $0.name == "url" })?.value,
           !urlValue.isEmpty,
           let parsed = URL(string: urlValue) {
            NSWorkspace.shared.open(parsed)
            return
        }

        presentError("Linkage 'open' URL needs an 'id', 'path', or 'url' parameter.")
    }

    private static func handleCapture(components: URLComponents?) {
        let actionString = components?.queryItems?.first(where: { $0.name == "action" })?.value
        let action = LinkageAction.parse(actionString)

        PluginRegistry.shared.captureFromFrontmostApp { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let reference):
                    guard let app = NSApp.delegate as? AppDelegate else { return }
                    if let action {
                        app.perform(action, for: reference)
                    } else {
                        app.showActionMenu(for: reference)
                    }
                case .failure(let error):
                    HUDWindow.show(message: error.userMessage)
                }
            }
        }
    }

    private static func handleStore(components: URLComponents?) {
        let items = components?.queryItems ?? []
        let actionString = items.first(where: { $0.name == "action" })?.value
        let action = LinkageAction.parse(actionString) ?? .copyLinkageLink
        let title = items.first(where: { $0.name == "title" })?.value

        if let urlValue = items.first(where: { $0.name == "url" })?.value, !urlValue.isEmpty {
            let reference = PluginRegistry.shared.makeReference(forURL: urlValue, title: title)
            DispatchQueue.main.async {
                (NSApp.delegate as? AppDelegate)?.perform(action, for: reference)
            }
            return
        }

        if let pathValue = items.first(where: { $0.name == "path" })?.value, !pathValue.isEmpty {
            let expanded = (pathValue as NSString).expandingTildeInPath
            let reference = PluginRegistry.shared.makeReference(forPath: expanded)
            DispatchQueue.main.async {
                (NSApp.delegate as? AppDelegate)?.perform(action, for: reference)
            }
            return
        }

        presentError("Linkage 'store' URL needs a 'url' or 'path' parameter.")
    }

    private static func handleHistory() {
        DispatchQueue.main.async {
            (NSApp.delegate as? AppDelegate)?.openLinkBrowser()
        }
    }

    private static func presentError(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Linkage"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
