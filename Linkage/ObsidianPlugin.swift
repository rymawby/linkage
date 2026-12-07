import AppKit
import ApplicationServices

final class ObsidianPlugin: LinkagePlugin {
    let id = "obsidian"
    let displayName = "Obsidian"
    let capturePriority = 15

    private static let obsidianBundleID = "md.obsidian"

    func canCapture(fromBundleID bundleID: String?) -> Bool {
        bundleID == ObsidianPlugin.obsidianBundleID
    }

    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Tier 1: System Events via Automation (no Accessibility needed for Linkage).
            if let reference = self.tryCaptureFromSystemEvents() {
                DispatchQueue.main.async { completion(.success(reference)) }
                return
            }
            // Tier 2: Direct Accessibility (when System Events automation isn't granted yet).
            if let reference = self.tryCaptureFromAccessibility() {
                DispatchQueue.main.async { completion(.success(reference)) }
                return
            }
            // Tier 3: Clipboard, with an obsidian:// URL.
            let clipResult = self.captureFromClipboard()
            DispatchQueue.main.async { completion(clipResult) }
        }
    }

    private func tryCaptureFromSystemEvents() -> TargetReference? {
        let source = """
        try
            tell application "System Events"
                tell process "Obsidian"
                    if not (exists window 1) then return ""
                    return name of front window
                end tell
            end tell
        on error
            return ""
        end try
        """

        guard let script = NSAppleScript(source: source) else { return nil }
        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        if errorInfo != nil { return nil }
        let title = (descriptor.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return nil }
        guard case .success(let reference) = ObsidianPlugin.parseWindowTitle(title, pluginID: id) else {
            return nil
        }
        return reference
    }

    private func tryCaptureFromAccessibility() -> TargetReference? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == ObsidianPlugin.obsidianBundleID else {
            return nil
        }

        if !AXIsProcessTrusted() {
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue()
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)

        var windowValue: CFTypeRef?
        let windowErr = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &windowValue
        )
        guard windowErr == .success, let windowRef = windowValue else { return nil }
        let window = windowRef as! AXUIElement

        var titleValue: CFTypeRef?
        let titleErr = AXUIElementCopyAttributeValue(
            window,
            kAXTitleAttribute as CFString,
            &titleValue
        )
        guard titleErr == .success,
              let title = titleValue as? String,
              !title.isEmpty else {
            return nil
        }

        guard case .success(let reference) = ObsidianPlugin.parseWindowTitle(title, pluginID: id) else {
            return nil
        }
        return reference
    }

    static func parseWindowTitle(_ title: String, pluginID: String) -> Result<TargetReference, LinkageError>? {
        let stripPattern = #"\s*[-—–]\s*Obsidian(\s+v[\d.]+)?\s*$"#
        let stripped = title
            .replacingOccurrences(of: stripPattern, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !stripped.isEmpty else { return nil }

        guard let sepRange = stripped.range(of: " - ", options: .backwards) else {
            return nil
        }
        let noteName = String(stripped[..<sepRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let vault = String(stripped[sepRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !noteName.isEmpty, !vault.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "vault", value: vault),
            URLQueryItem(name: "file", value: noteName),
        ]
        guard let url = components.url else { return nil }

        let payload: [String: String] = [
            "url": url.absoluteString,
            "vault": vault,
            "file": noteName,
        ]
        return .success(TargetReference(pluginID: pluginID, payload: payload))
    }

    private func captureFromClipboard() -> Result<TargetReference, LinkageError> {
        let pasteboard = NSPasteboard.general

        var candidate: String?
        if let url = pasteboard.string(forType: .URL), !url.isEmpty {
            candidate = url
        } else if let s = pasteboard.string(forType: .string) {
            candidate = s
        }

        guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return .failure(.noSelection(missingURLMessage))
        }

        guard let urlString = ObsidianPlugin.extractObsidianURL(from: raw) else {
            return .failure(.noSelection(missingURLMessage))
        }

        var payload: [String: String] = ["url": urlString]
        if let url = URL(string: urlString),
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            if let vault = components.queryItems?.first(where: { $0.name == "vault" })?.value,
               !vault.isEmpty {
                payload["vault"] = vault
            }
            if let file = components.queryItems?
                .first(where: { ["file", "filepath"].contains($0.name) })?.value,
               !file.isEmpty {
                payload["file"] = file
            }
        }

        return .success(TargetReference(pluginID: id, payload: payload))
    }

    private var missingURLMessage: String {
        "Linkage couldn't read Obsidian's window title. Either:\n• Grant Automation for \"System Events\" (System Settings → Privacy & Security → Automation → Linkage), or\n• Run \"Copy Obsidian URL\" in Obsidian first and trigger Linkage again."
    }

    static func extractObsidianURL(from text: String) -> String? {
        if text.lowercased().hasPrefix("obsidian://") {
            return text
        }
        let pattern = #"obsidian://[^\s)\]\"']+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let r = Range(match.range, in: text) else {
            return nil
        }
        return String(text[r])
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
            completion(.failure(.openFailed("Obsidian deep link")))
        }
    }

    func metadata(for reference: TargetReference) -> TargetMetadata {
        let urlString = reference.payload["url"] ?? ""
        let filePath = reference.payload["file"] ?? ""
        let vault = reference.payload["vault"] ?? ""

        let title: String
        if !filePath.isEmpty {
            let last = (filePath as NSString).lastPathComponent
            let stripped = (last as NSString).deletingPathExtension
            title = stripped.isEmpty ? last : stripped
        } else {
            title = "Obsidian note"
        }

        var subtitleParts: [String] = []
        if !vault.isEmpty { subtitleParts.append(vault) }
        if !filePath.isEmpty { subtitleParts.append(filePath) }
        let subtitle = subtitleParts.isEmpty
            ? (urlString.isEmpty ? nil : urlString)
            : subtitleParts.joined(separator: " / ")

        let icon: NSImage = {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ObsidianPlugin.obsidianBundleID) {
                return NSWorkspace.shared.icon(forFile: appURL.path)
            }
            return NSImage(systemSymbolName: "note.text", accessibilityDescription: "Obsidian") ?? NSImage()
        }()
        icon.size = NSSize(width: 32, height: 32)

        return TargetMetadata(title: title, subtitle: subtitle, icon: icon, exists: true)
    }

    func dedupeKey(for reference: TargetReference) -> String {
        let vault = reference.payload["vault"] ?? ""
        let file = reference.payload["file"] ?? ""
        if !vault.isEmpty || !file.isEmpty {
            return "obsidian:\(vault):\(file)"
        }
        return "obsidian:url:\(reference.payload["url"] ?? "")"
    }

    func supportedActions(for reference: TargetReference) -> Set<LinkageAction> {
        [.copyLinkageLink, .copyMarkdownLink, .loopToCopiedLink, .sendToInbox]
    }
}
