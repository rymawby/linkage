import AppKit

final class OutlookPlugin: LinkagePlugin {
    let id = "outlook"
    let displayName = "Outlook"
    let capturePriority = 20

    private static let outlookBundleIDs: Set<String> = [
        "com.microsoft.Outlook"
    ]

    private static let outlookHosts: Set<String> = [
        "outlook.office.com",
        "outlook.office365.com",
        "outlook.live.com",
        "outlook.cloud.microsoft",
    ]

    func canCapture(fromBundleID bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return OutlookPlugin.outlookBundleIDs.contains(bundleID)
    }

    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = self.runCapture()
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func runCapture() -> Result<TargetReference, LinkageError> {
        switch tryAppleScript() {
        case .success(let reference):
            return .success(reference)
        case .failure(let error):
            // Hard failures we should not paper over.
            switch error {
            case .automationDenied, .appNotRunning:
                return .failure(error)
            default:
                break
            }
        }

        if let reference = tryClipboardCapture() {
            return .success(reference)
        }

        return .failure(.noSelection(
            "In New Outlook, right-click the email → Copy Link, then try again."
        ))
    }

    private func tryAppleScript() -> Result<TargetReference, LinkageError> {
        let source = """
        tell application "Microsoft Outlook"
            set sel to selection
            if (count of sel) is 0 then
                return ""
            end if
            set msg to item 1 of sel
            try
                set msgID to id of msg as string
            on error
                return ""
            end try
            set msgSubject to ""
            try
                set msgSubject to subject of msg
            end try
            set msgSender to ""
            try
                set msgSender to email address of sender of msg
            end try
            return msgID & "\u{1F}" & msgSubject & "\u{1F}" & msgSender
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
            if code == -1743 { return .failure(.automationDenied("Microsoft Outlook")) }
            if code == -600 { return .failure(.appNotRunning("Microsoft Outlook")) }
            return .failure(.scriptFailed(message))
        }

        let combined = descriptor.stringValue ?? ""
        let parts = combined.components(separatedBy: "\u{1F}")
        guard let messageID = parts.first, !messageID.isEmpty else {
            return .failure(.noSelection("No email selected in Outlook"))
        }
        let subject = parts.count > 1 ? parts[1] : ""
        let sender = parts.count > 2 ? parts[2] : ""

        var payload: [String: String] = [
            "messageID": messageID,
            "url": "outlook://\(messageID)"
        ]
        if !subject.isEmpty { payload["subject"] = subject }
        if !sender.isEmpty { payload["sender"] = sender }
        return .success(TargetReference(pluginID: id, payload: payload))
    }

    private func tryClipboardCapture() -> TargetReference? {
        let pasteboard = NSPasteboard.general

        var candidate: String?
        if let url = pasteboard.string(forType: .URL), !url.isEmpty {
            candidate = url
        } else if let s = pasteboard.string(forType: .string) {
            candidate = s
        }

        guard var urlString = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !urlString.isEmpty else {
            return nil
        }

        if urlString.hasPrefix("\"") && urlString.hasSuffix("\"") && urlString.count >= 2 {
            urlString = String(urlString.dropFirst().dropLast())
        }

        guard isOutlookURL(urlString) else { return nil }

        var payload: [String: String] = ["url": urlString]
        if let subject = subjectFromHTMLPasteboard(pasteboard) {
            payload["subject"] = subject
        }
        return TargetReference(pluginID: id, payload: payload)
    }

    private func isOutlookURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        if lower.hasPrefix("outlook://") || lower.hasPrefix("ms-outlook://") {
            return true
        }
        if let url = URL(string: urlString), let host = url.host?.lowercased() {
            return OutlookPlugin.outlookHosts.contains(host)
        }
        return false
    }

    private func subjectFromHTMLPasteboard(_ pasteboard: NSPasteboard) -> String? {
        guard let html = pasteboard.string(forType: .html),
              let data = html.data(using: .utf8) else { return nil }
        do {
            let attr = try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.html],
                documentAttributes: nil
            )
            let plain = attr.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty && URL(string: plain)?.scheme == nil {
                return plain
            }
        } catch {
            return nil
        }
        return nil
    }

    func canHandle(_ reference: TargetReference) -> Bool {
        reference.pluginID == id
    }

    func open(_ reference: TargetReference, completion: @escaping (Result<Void, LinkageError>) -> Void) {
        guard let urlString = reference.payload["url"], let url = URL(string: urlString) else {
            completion(.failure(.unknownReference))
            return
        }
        if NSWorkspace.shared.open(url) {
            completion(.success(()))
        } else {
            completion(.failure(.openFailed("Outlook deep link")))
        }
    }

    func metadata(for reference: TargetReference) -> TargetMetadata {
        let subject = (reference.payload["subject"]?.isEmpty == false ? reference.payload["subject"] : nil) ?? "Outlook email"
        let sender = reference.payload["sender"]?.isEmpty == false ? reference.payload["sender"] : nil
        let urlString = reference.payload["url"] ?? ""
        let subtitle = sender ?? URL(string: urlString)?.host ?? urlString.nilIfEmpty
        let icon: NSImage = {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.Outlook") {
                return NSWorkspace.shared.icon(forFile: appURL.path)
            }
            return NSImage(systemSymbolName: "envelope", accessibilityDescription: "Outlook") ?? NSImage()
        }()
        icon.size = NSSize(width: 32, height: 32)
        return TargetMetadata(
            title: subject,
            subtitle: subtitle,
            icon: icon,
            exists: true
        )
    }

    func dedupeKey(for reference: TargetReference) -> String {
        if let messageID = reference.payload["messageID"], !messageID.isEmpty {
            return "outlook:msg:\(messageID)"
        }
        return "outlook:url:\(reference.payload["url"] ?? "")"
    }

    func supportedActions(for reference: TargetReference) -> Set<LinkageAction> {
        [.copyLinkageLink, .copyMarkdownLink, .loopToCopiedLink, .sendToInbox]
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
