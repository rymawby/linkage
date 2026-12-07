import AppKit

final class URLPlugin: LinkagePlugin {
    let id = "url"
    let displayName = "URL"
    let capturePriority = 5

    private struct BrowserAdapter {
        let bundleID: String
        let appName: String
        let urlExpression: String
        let titleExpression: String
    }

    private static let browsers: [BrowserAdapter] = [
        BrowserAdapter(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            urlExpression: "URL of current tab of front window",
            titleExpression: "name of current tab of front window"
        ),
        BrowserAdapter(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            urlExpression: "URL of active tab of front window",
            titleExpression: "title of active tab of front window"
        ),
        BrowserAdapter(
            bundleID: "company.thebrowser.Browser",
            appName: "Arc",
            urlExpression: "URL of active tab of front window",
            titleExpression: "title of active tab of front window"
        ),
        BrowserAdapter(
            bundleID: "com.microsoft.edgemac",
            appName: "Microsoft Edge",
            urlExpression: "URL of active tab of front window",
            titleExpression: "title of active tab of front window"
        ),
        BrowserAdapter(
            bundleID: "com.brave.Browser",
            appName: "Brave Browser",
            urlExpression: "URL of active tab of front window",
            titleExpression: "title of active tab of front window"
        ),
    ]

    func canCapture(fromBundleID bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return URLPlugin.browsers.contains { $0.bundleID == bundleID }
    }

    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard let bundleID,
              let adapter = URLPlugin.browsers.first(where: { $0.bundleID == bundleID }) else {
            completion(.failure(.scriptFailed("no supported browser is frontmost")))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = self.captureFromBrowser(adapter)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func captureFromBrowser(_ adapter: BrowserAdapter) -> Result<TargetReference, LinkageError> {
        let source = """
        tell application "\(adapter.appName)"
            set tabURL to \(adapter.urlExpression)
            set tabTitle to \(adapter.titleExpression)
            return tabURL & "\u{1F}" & tabTitle
        end tell
        """

        guard let script = NSAppleScript(source: source) else {
            return .failure(.scriptFailed("script compile failed"))
        }
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        if let error = errorInfo {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "unknown error"
            if code == -1743 { return .failure(.automationDenied(adapter.appName)) }
            if code == -600 { return .failure(.appNotRunning(adapter.appName)) }
            return .failure(.scriptFailed(message))
        }

        let combined = descriptor.stringValue ?? ""
        let parts = combined.components(separatedBy: "\u{1F}")
        guard let urlString = parts.first, !urlString.isEmpty else {
            return .failure(.noSelection("No active tab in \(adapter.appName)"))
        }
        let title = parts.count > 1 ? parts[1] : ""
        var payload: [String: String] = ["url": urlString]
        if !title.isEmpty { payload["title"] = title }
        return .success(TargetReference(pluginID: id, payload: payload))
    }

    func canHandle(_ reference: TargetReference) -> Bool {
        reference.pluginID == id || (reference.payload["url"] != nil && reference.pluginID != "outlook")
    }

    func open(_ reference: TargetReference, completion: @escaping (Result<Void, LinkageError>) -> Void) {
        guard let urlString = reference.payload["url"], let url = URL(string: urlString) else {
            completion(.failure(.unknownReference))
            return
        }
        if NSWorkspace.shared.open(url) {
            completion(.success(()))
        } else {
            completion(.failure(.openFailed(urlString)))
        }
    }

    func metadata(for reference: TargetReference) -> TargetMetadata {
        let urlString = reference.payload["url"] ?? ""
        let url = URL(string: urlString)
        let title = reference.payload["title"]?.nilIfEmpty
            ?? url?.host
            ?? urlString.nilIfEmpty
            ?? "URL"
        let subtitle: String
        if let url, let host = url.host {
            let path = url.path
            subtitle = path.isEmpty || path == "/" ? host : "\(host)\(path)"
        } else {
            subtitle = urlString
        }
        let icon: NSImage = NSImage(systemSymbolName: "globe", accessibilityDescription: "URL") ?? NSImage()
        icon.size = NSSize(width: 32, height: 32)
        return TargetMetadata(title: title, subtitle: subtitle, icon: icon, exists: true)
    }

    func dedupeKey(for reference: TargetReference) -> String {
        "url:\(reference.payload["url"] ?? "")"
    }

    func supportedActions(for reference: TargetReference) -> Set<LinkageAction> {
        [.copyLinkageLink, .copyMarkdownLink, .loopToCopiedLink, .sendToInbox]
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
